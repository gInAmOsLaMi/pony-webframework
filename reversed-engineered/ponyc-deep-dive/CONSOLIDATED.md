# The Actual Layer — Consolidated Deep Understanding

A unified understanding of the Pony language's actual layer, synthesized from
five deep-dives: compiler, runtime, stdlib, C-to-Pony bridge, and tools. Each
deep-dive studied the actual source code from the fresh GitHub clone. This
document pulls them together into one coherent picture.

**Total source knowledge: 2,856 lines across 5 reports.**

---

## The Big Picture

Pony is a compiled, actor-safe language. The actual layer has five components
that work together:

```
Pony source code
    ↓
ponyc (the compiler driver)  ←→  pony-lint, pony-doc, pony-lsp (shared library)
    ↓
ponyc-compiler (the actual compiler, links libponyc)
    ↓  pass pipeline: parse → sugar → scope → refer → expr → reach → paint → LLVM IR
    ↓
LLVM IR (per module)
    ↓
ponylink (the linker, wraps LLD)
    ↓
native binary (links libponyrt + C libraries)
    ↓
libponyrt (the runtime: actors, ORCA GC, scheduler, ASIO, memory)
    ↓
C libraries (OpenSSL, libpq, inotify — via the FFI bridge)
```

The stdlib (`packages/`) ships with the compiler and provides the foundation
types, collections, networking, and utilities. The tools share a common library
(`pony_compiler`) that wraps libponyc's C API for resumable compilation.

---

## 1. The Compiler (484 lines — `compiler/README.md`)

### The Pass Pipeline

ponyc is a pass-based compiler with ~20 passes. The pipeline (defined in
`src/libponyc/pass/pass.h`):

```
PASS_PARSE → PASS_SYNTAX → PASS_SUGAR → PASS_SCOPE → PASS_IMPORT →
PASS_NAME_RESOLUTION → PASS_TYPEALIAS_RECURSION → PASS_FLATTEN →
PASS_TRAITS → PASS_REFER → PASS_EXPR → PASS_COMPLETENESS →
PASS_VERIFY → PASS_FINALISER → PASS_C → PASS_REACH → PASS_PAINT →
PASS_LLVM_IR → PASS_BITCODE
```

Passes are grouped into three categories:
- **File passes** (parse, syntax) — run per source file
- **AST passes** (sugar through finaliser) — run on the whole program
- **Generate passes** (reach, paint, codegen) — produce LLVM IR

The key innovation: when a pass creates new sub-ASTs (e.g., sugar expanding a
for-loop), the compiler "catches up" those sub-ASTs by running subsequent passes
on them. Each AST node tracks which pass it's been through via a 5-bit bitmask
(`AST_FLAG_PASS_MASK = 0x1F`). This recursive catch-up mechanism handles
compiler-generated code transparently.

### Capability Tracking

Pony's reference capabilities (iso, trn, ref, val, box, tag) are tracked as a
**series of recorded changes**, not just current state. The `cap.c` file records
every conversion, view, and ephemerality operation as `TK_CAPENTRY` nodes. The
function `cap_series_replay()` replays these changes to determine the current
capability. This enables precise error messages and correct handling of viewpoint
adaptation.

### Code Generation

The compiler generates LLVM IR directly (not C source). Each Pony type becomes an
LLVM type: primitives map to LLVM integer/float types, classes/actors become LLVM
structs with a descriptor pointer, traits/interfaces become opaque `i8*` pointers.

For each `be` (behaviour) method, the compiler generates two functions: a **sender**
(allocates a message via `pony_alloc_msg()`, packs arguments, sends via
`pony_sendv()`) and a **handler** (receives the message, destructures it, traces
fields for GC, calls the method body).

### The Builtin Package

The builtin package (`packages/builtin/`) is always in scope, loaded first. It
contains: FFI declarations to runtime functions (`@pony_ctx`, `@pony_alloc`,
`@pony_sendv`), primitive types special-cased in codegen, and arithmetic traits.
**Actual file count: 30 files (29 .pony + 1 .pony-lint.json)** — the stdlib
deep-dive incorrectly reported 34.

---

## 2. The Runtime (719 lines — `runtime/README.md`)

### The Actor Model

Actors are C structs (`pony_actor_t`) with message queues, heaps, and GC state.
Messages are sent via `pony_sendv()`, which pushes to the receiver's queue and
schedules the actor if needed. The queue uses a lowest-bit-as-empty-flag technique
on the head pointer with `memory_order_acq_rel` exchange.

**Key insight: actors are scheduled by the sender, not the receiver.** When actor A
sends to B, B is pushed onto A's scheduler's run queue. This improves cache locality.

### ORCA (The Garbage Collector)

ORCA combines ownership types with reference counting to avoid stop-the-world
pauses. Each actor has a private heap and GC state. Reference counts are updated
via write barriers on every send/receive. The cycle detector runs periodically on
scheduler 0 and can be disabled with `--ponynoblock`.

**Key insight: epoch-based tracing.** ORCA uses an epoch system (the `mark` field)
to detect first visits in a trace without clearing marks between operations.

**Acquire/Release protocol:** when an actor sends an object and the receiver's
reference count would go to zero, the sender "borrows" references by sending an
ACQUIRE message, keeping the receiver alive until the sender sends RELEASE.

### The Scheduler

A pool of scheduler threads (one per CPU core by default) with work-stealing queues.
Scheduler 0 coordinates shutdown and runs the cycle detector. The scheduler maintains
a `blocked_map` to avoid stealing from blocked schedulers.

### ASIO (The Event Loop)

Platform-specific event loops: epoll (Linux), kqueue (macOS/BSD), I/O completion
ports (Windows). Events are sent as messages to owning actors. The inject queue is
the escape hatch for non-scheduler threads (ASIO thread, cycle detector).

### Memory Allocation

Tiered system: pool allocator (size-class based) → heap allocator (per-actor chunks)
→ pagemap (radix tree for fast address→owner lookups). The pagemap is the glue
between memory and ownership for cross-actor GC tracing.

---

## 3. The Standard Library (920 lines — `stdlib/README.md`)

### Structure

The stdlib lives in `packages/` inside the ponyc repo. **38 packages total** (the
stdlib deep-dive reported 43 — the verification subagent counted 38 from the fresh
clone). Key packages:

- **builtin** (30 files) — the foundation. FFI declarations, primitives, Array, String, Pointer.
- **net** (112 files) — the largest package. TCP/UDP/TLS networking on ASIO.
- **collections** (14 files) — Array, Map, Set, List, persistent data structures.
- **json** (30 files) — built on persistent collections (val + structural sharing).
- **http_client** (60 files) — HTTP client.
- **uri** (38 files) — URI parsing (RFC 3986).

### The Builtin Package (The Foundation)

The builtin package is the compiler's contract with the runtime. `use @name[ReturnType](args)`
FFI declarations and `compile_intrinsic` keywords are how the compiler generates code
that links into libponyrt and system libraries. `Pointer[A]` is the key bridge: a struct
(no runtime type info), most methods private, all operations are compiler intrinsics.

### The Net Package's Three-Layer Architecture

The most important design pattern for a web framework:
1. **Backend traits** (`TCPBackend`, `AsioBackend`) — abstract the runtime
2. **Connection classes** (`TCPConnection`, `TCPListener`) — I/O state machines
3. **Actor traits** (`TCPConnectionActor`, `TCPListenerActor`) — your code implements these

The `ReadAction` return type (`KeepReading` / `YieldReading`) for flow control in
the read loop is an elegant cooperative scheduling pattern.

### Error Handling

Errors are values, not exceptions. The `?` partial function marker is part of the type
signature. Methods either raise (for exceptional conditions) or return errors as data
(for expected failure modes). JSON returns `(JSONValue | JSONParseError)`, File returns
`(File | FileErrNo)`.

### Authority Hierarchy

Capability-based authority is enforced at the type level. `AmbientAuth` is the root;
every resource-creating constructor requires a specific authority derived from it.
`TCPListener` requires `TCPListenAuth`, `File` requires `FilePath` (which requires
authority). This is the principle of least authority made concrete.

---

## 4. The C-to-Pony Bridge (327 lines — `c-to-pony-bridge/README.md`)

### How FFI Declarations Work

When Pony writes `use @printf[I32](fmt: Pointer[U8])`, the declaration is stored in a
**program-wide symbol table** (not package-scoped). The lookup is in `ffi_get_decl`
(`src/libponyc/pkg/ifdef.c:453`). Any package can call `@printf` if the declaration is
visible. The `@` prefix marks a bare function name.

### Type Marshalling

All C pointers become LLVM `ptr` types. The `void_star_param` function
(`src/libponyc/expr/ffi.c:11`) allows any `Pointer[A]`, `NullablePointer[A]`, or `USize`
to be passed where `Pointer[None]` is expected. The type parameter is erased — C doesn't
have generic pointers.

**Capabilities don't affect C types** — they're purely compile-time. At the C level, all
references to the same type are the same pointer. The one exception is `@` (bare), which
sets the C calling convention via `codegen_use_c_abi`.

### GC Integration

Before every FFI call, the compiler inserts a call to `ponyint_gc_native_alias`
(`src/libponyc/codegen/gencall.c:2625`). This tells the GC that the C function may have
captured references to heap objects. Without this, the GC could collect an object that C
code still holds a pointer to. This is the runtime's defense against use-after-free across
the FFI boundary.

### The Linker

The `use "lib:foo"` directive is processed by `use_library`
(`src/libponyc/pkg/program.cc:290`), which adds the library name to the program's `libs`
list. Later, `program_lib_build_args` (line 343) converts this to `-lssl` linker arguments.
The actual linking is done by `ponylink` (`src/ponylink/main.cc`), a standalone LLD wrapper.
The compiler and linker are separate processes.

### Safety Implications

The FFI is a **trust boundary, not a safety boundary**. The compiler does type checking at
the Pony level but cannot verify anything about the C side. If C mutates data through a
`val` or `tag` reference, the type system's guarantees are silently violated. This is why
the FFI audit skill exists — to check that C doesn't mutate Pony data through non-mutable
refcaps.

---

## 5. The Tools (406 lines — `tools/README.md`)

### ponyc is Two Programs

The user-facing `ponyc` binary is a thin POSIX driver that spawns `ponyc-compiler` as a
child process, waits for compilation, then runs `ponylink` separately. This separation
exists so the compiler's LLVM memory is fully released before linking.

### The Shared Library

The tools share `pony_compiler` (in `tools/lib/ponylang/pony_compiler/`), which wraps
libponyc's C API in Pony. It provides `CompileSession` — resumable compilation sessions
that let tools stop at a specific pass (e.g., `PassParse` for syntax-only checks, then
`continue_to(PassExpr)` for type-aware analysis). This is the foundation for pony-lint,
pony-doc, and pony-lsp.

### pony-lint's GC-Driven Architecture

pony-lint processes one module per actor behavior call so the garbage collector can collect
each module's `Program val` (and its C-level AST) between compilations. This prevents memory
accumulation in repos with many modules.

### corral's Backtracking Solver

corral uses a backtracking dependency solver — not a simple "pick highest version." It walks
up the constraint tree trying alternative versions when transitive dependency conflicts arise.
The lock file records exact revisions for reproducibility.

### ponylink's Job Protocol

The link handoff uses a pipe with NUL-terminated strings. It handles signal races (blocking
signals in children until they set `SIG_IGN`), pipe lifecycle (CLOEXEC, reading until all
writers close), and cleanup on failure (`--abandon` mode).

---

## Discrepancies Found

During the deep-dives and verification, a few discrepancies were found:

1. **Builtin package file count**: The stdlib deep-dive reported "34 files." The
   verification subagent counted **30 files** (29 .pony + 1 .pony-lint.json) from the
   fresh clone. The stdlib report is off by 4-5.

2. **Total package count**: The stdlib deep-dive reported "43 packages." The
   verification subagent counted **38 packages** from the fresh clone.

These discrepancies are noted for correction during consolidation. The deep-dives are
otherwise accurate — they cite specific files, functions, and line numbers from the
actual source.

---

## How This Feeds the Mission

This consolidated understanding is the foundation for:

1. **The 22 code re-implementation subagents** — when re-implementing stallion, hobby,
   templates, etc., the subagents will understand what they're building on (the runtime,
   the stdlib, the FFI boundary) because of this deep understanding.

2. **The bug-hunting lens** — knowing how ORCA works, how the FFI trust boundary works,
   how the scheduler distributes work, and how the compiler generates code lets us spot
   where bugs could sneak in.

3. **The "don't reinvent — integrate" strategy** — understanding the actual layer lets us
   study other ecosystems (Node, Go, Rust) and integrate their best ideas into Pony,
   knowing exactly how Pony works underneath.

4. **The best Pony applications** — deep understanding of the actual layer is what
   separates "code that works" from "the best code."