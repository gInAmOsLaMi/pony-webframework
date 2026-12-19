# The C-to-Pony Bridge: How ponyc Connects to C

## Overview

Pony is a managed, actor-safe language with reference counting and GC. Yet its runtime is written in C, and it calls C libraries (OpenSSL, libpq, inotify) through a well-defined FFI boundary. This document traces how that boundary works: how `use @` declarations become C calls, how Pony types map to C types, how the runtime uses C, how packages call C libraries, and how the linker ties it together.

The compiler is `ponyc`, a C program (with some C++ codegen files). The compiler produces LLVM bitcode, which is linked by `ponylink` (a standalone LLD wrapper) into the final executable. The FFI bridge lives in four places: the AST pass (`expr/ffi.c`), the codegen (`codegen/gencall.c`), the package system (`pkg/program.cc`, `pkg/use.c`), and the linker (`ponylink/main.cc`).

---

## How FFI Declarations Work

### The Pony syntax

A Pony FFI declaration looks like:

```pony
use @printf[I32](fmt: Pointer[U8])
```

This is a `use` command with a `TK_FFIDECL` child (not a string URI). The `@` prefix marks a bare function name. The `[]` brackets specify the return type. The `()` lists parameters with their Pony types.

### Declaration lookup: `ffi_get_decl` (src/libponyc/pkg/ifdef.c, line 453)

When the compiler encounters an FFI call like `@printf(...)`, it needs to find the matching declaration. The lookup is in `ffi_get_decl`:

1. It takes the name from the call's first child (e.g. `@printf`), stored as a string.
2. It looks up the name in the current `ifdef` scope's symbol table (line 468-470).
3. If not found, it calls `find_ffi_decl` (line 480) which searches all modules in the program for a `TK_FFIDECL` with a matching name, respecting `ifdef` conditions (platform guards like `if windows`).
4. The result is cached in the symbol table with `SYM_FFIDECL` status (line 490) so subsequent calls to the same FFI function reuse the declaration.

The key insight: FFI declarations are **not** scoped to a single package. They are visible program-wide, just like other symbols, but they are looked up by the `@name` syntax rather than by dotted paths.

### Type checking: `declared_ffi` (src/libponyc/expr/ffi.c, line 37)

Before codegen, `declared_ffi` checks that the call site's arguments match the declaration's parameters:

- Each argument is coerced to the parameter type via `coerce_literals` (line 55).
- Tuples are rejected as FFI arguments (line 66-69).
- Each argument is checked as a subtype of the parameter type (line 76).
- There is a special case for `Pointer[None]` parameters: `void_star_param` (line 11) allows `Pointer[A]`, `NullablePointer[A]`, or `USize` to be passed where `Pointer[None]` is expected. This is how you pass typed pointers to C functions that take `void*`.
- The declaration's return type is stored on the call AST via `ast_settype(call, ret_type)` (line 158), so codegen knows what type to expect back.
- The declaration AST itself is stored via `ast_setdata(call, decl)` (line 157), so codegen can read the parameter types and annotations.

### No-alloc enforcement (src/libponyc/expr/ffi.c, line 162)

A method marked `\noalloc\` cannot contain an FFI call. This is checked by `check_noalloc_ffi` (line 162), which walks up the AST to find the enclosing `fun`/`be`/`new` and checks for the `noalloc` annotation.

### Codegen: `gen_ffi` (src/libponyc/codegen/gencall.c, line 2226)

This is where the FFI call becomes an LLVM IR instruction. The function has two paths:

**Normal path** (line 2395 onward):

1. Strip the leading `@` from the function name: `const char* f_name = ast_name(id) + 1;` (line 2231).
2. Check if it's an intrinsic (`llvm.*` or `internal.*` prefix) — these get special treatment.
3. Look up or declare the C function in the LLVM module via `declare_ffi` (line 2096). This function:
   - Reads the declaration's parameter types.
   - Maps each Pony parameter type to its LLVM `use_type` via `((compile_type_t*)pt->c_type)->use_type` (line 2134).
   - Handles variadic arguments (detected by `TK_ELLIPSIS` in the parameter list, line 2105).
   - Builds the LLVM function type with `LLVMFunctionType` (line 2141).
   - Adds the function to the module with `LLVMAddFunction` (line 2142).
4. For each argument, generate the expression and cast it to the C parameter type via `cast_ffi_arg` (line 2183). This function:
   - If the types match, passes through.
   - If sizes match but types differ (pointer vs integer), inserts `LLVMBuildIntToPtr` or `LLVMBuildPtrToInt`.
   - If sizes don't match, reports an error.
5. Call `gencall_runtime(c, "ponyint_gc_native_alias", ...)` before the call (line 2625). This tells the GC that the FFI call may alias heap objects, preventing the GC from making assumptions about pointer liveness.
6. Build the LLVM call via `build_ffi_call` (line 2076), which is a thin wrapper around `LLVMBuildCall2`.
7. Handle the return value: if the C function returns void and the Pony return type is `None`, use the `None` singleton instance. Otherwise, cast the result to the expected type.

**By-value path** (line 2276 onward): When the declaration has a `\by_value\` annotation on the return type or any parameter, the FFI call goes through a generated thunk function (`__pony_thunk_<name>`). This is used for C functions that take or return structs by value, which need special calling convention handling. The thunk is generated elsewhere and looked up by name (line 2307).

### Calling conventions: bare methods and `_final`

Pony methods normally use `LLVMFastCallConv` (with some register-level optimizations), except on ILP32 platforms where `LLVMCCallConv` is used. But two special cases always get `LLVMCCallConv`:

1. **Bare methods** (capability `TK_AT`, declared as `fun @foo(): ...`): in `genfun.c` (line 444-465), when a method's capability is `TK_AT`, the codegen calls `codegen_use_c_abi` to force the C calling convention.

2. **Finalisers** (`_final` methods): in `genfun.c` (line 964), `_final` methods explicitly get `LLVMSetFunctionCallConv(c_m->func, LLVMCCallConv)`.

The `codegen_use_c_abi` function is defined in `codegen.c` (line 1918-1921):

```c
void codegen_use_c_abi(compile_t* c, LLVMValueRef fun)
{
  LLVMSetFunctionCallConv(fun, LLVMCCallConv);
}
```

This is how Pony methods that are meant to be callable from C (or from FFI) get the right ABI. The `@` cap on a method means "bare" — no receiver, C-compatible calling convention. The `_final` special case ensures that finalisers, which are called by the runtime from C, use the C calling convention.

---

## Type Marshalling: Pony Type -> C Type

The mapping happens in `make_opaque_struct` (src/libponyc/codegen/gentype.c, line 62). Each Pony type gets a `compile_type_t` with a `use_type` (the LLVM type used in function signatures) and a `mem_type` (the LLVM type used in struct fields).

### Primitive types

| Pony Type | LLVM `use_type` | LLVM `mem_type` | Notes |
|-----------|----------------|-----------------|-------|
| `Bool` | `i1` | `i8` (or `i32` on PPC32 macOS) | Line 127-133 |
| `I8` | `i8` | `i8` | |
| `U8` | `i8` | `i8` | Unsigned, same width |
| `I16` | `i16` | `i16` | |
| `U16` | `i16` | `i16` | |
| `I32` | `i32` | `i32` | |
| `U32` | `i32` | `i32` | |
| `I64` | `i64` | `i64` | |
| `U64` | `i64` | `i64` | |
| `I128` | `i128` | `i128` | |
| `U128` | `i128` | `i128` | |
| `ILong` | `i32` (ilp32/llp64) or `i64` (lp64) | same | Platform-dependent |
| `ULong` | `i32` (ilp32/llp64) or `i64` (lp64) | same | Platform-dependent |
| `ISize` | `i32` (ilp32/llp64) or `i64` (lp64) | same | Platform-dependent |
| `USize` | `i32` (ilp32/llp64) or `i64` (lp64) | same | Platform-dependent |
| `F32` | `f32` | `f32` | |
| `F64` | `f64` | `f64` | |

The platform-dependent types (`ILong`, `ULong`, `ISize`, `USize`) are determined by the target triple's data model: `ilp32` (32-bit), `lp64` (64-bit Linux/macOS), or `llp64` (64-bit Windows). See lines 95-120.

### Pointer types

| Pony Type | LLVM `use_type` | LLVM `mem_type` |
|-----------|----------------|-----------------|
| `Pointer[T]` | `ptr` (pointer) | `ptr` |
| `NullablePointer[T]` | `ptr` | `ptr` |

Both `Pointer[T]` and `NullablePointer[T]` are just raw pointers in LLVM IR (lines 135-143). The type parameter `T` is erased at the C level — C doesn't have generic pointers. This is why `Pointer[None]` is used as the C `void*` equivalent: the `void_star_param` function in `ffi.c` (line 11) allows any `Pointer[A]` to be passed where `Pointer[None]` is expected.

### Reference types (class, actor, primitive)

For non-primitive types, `use_type` is a pointer to the type's struct (`structure_ptr = c->ptr`), and `mem_type` is the same. The struct itself has a descriptor pointer at offset 0 (for GC), followed by the fields. See `make_struct` (line 330).

For interfaces and traits, both `use_type` and `mem_type` are just `ptr` (line 73-76). This is because interface references are just object pointers — the actual type is determined at runtime via the descriptor.

### Union and intersection types

Both `TK_UNIONTYPE` and `TK_ISECTTYPE` map to `ptr` (line 153-155). These are just object pointers at the C level.

### Tuples

Tuples get a named LLVM struct type (line 148-151). The `use_type` is the struct itself (not a pointer). For FFI return types, tuples are handled specially in `ffi_return_type` (gencall.c, line 1984): the struct elements are extracted and a new unnamed struct type is built, with `Bool` elements mapped to `i1`.

### Capability mapping

Capabilities (`iso`, `trn`, `val`, `ref`, `box`, `tag`, `@`) do **not** affect the C type. They are purely a compile-time discipline. At the C level, all references to the same type are the same pointer. The capability system is enforced by the compiler's type checker, not by the runtime.

The one exception is `TK_AT` (bare), which affects the calling convention: bare methods use the C calling convention (`codegen_use_c_abi`, genfun.c line 430).

---

## The Runtime's C Layer

### ASIO (src/libponyrt/asio/)

The ASIO (Asynchronous I/O) layer is written in C and uses platform-specific event mechanisms:

- `epoll.c` — Linux
- `kqueue.c` — FreeBSD/macOS
- `event.c` — Windows (overlapped I/O)
- `emscripten.c` — WebAssembly
- `sock_notify.c` — socket notification abstraction

The ASIO layer is called from Pony code through FFI declarations like:

```pony
use @pony_os_recvfrom[U8](event: AsioEventID, ...)
```

This is declared in `packages/net/_os_recvfrom.pony`. The C functions (`pony_os_recvfrom`, etc.) are implemented in `libponyrt` and linked into the final executable.

### GC (src/libponyrt/gc/)

The GC is a concurrent, mark-sweep, reference-counting hybrid. Key files:

- `gc.c` / `gc.h` — Main GC logic. The `gc_t` struct (gc.h line 17) holds the mark state, reference count, object map, actor map, and delta map.
- `actormap.c` — Maps actors to their heap objects.
- `objectmap.c` — Maps objects to their metadata.
- `delta.c` — Tracks changes between GC cycles.
- `cycle.c` — Cycle detection for reference-counted objects.
- `marklocal.c` — Local marking (per-actor).
- `trace.c` — Traces object graphs.

The GC interacts with the generated code through:

1. **Type descriptors**: Each Pony type gets a descriptor (`pony_type_t`) that includes a trace function. The trace function is generated by `make_trace` (gentype.c, line 618) and tells the GC how to find pointers in the object.

2. **GC context**: Every function that might allocate or send messages gets a `ctx` parameter (the `pony_ctx_t*`). This is injected by `codegen_ctx` (codegen.c, line 2340).

3. **GC polls**: The compiler inserts GC poll points at function entry and at loop back-edges. These check whether a GC cycle is in progress and, if so, pause and participate.

4. **FFI alias**: Before every FFI call, `ponyint_gc_native_alias` is called (gencall.c, line 2625). This tells the GC that the C function may have captured references to heap objects, so the GC must be conservative about collecting them.

### Memory allocation

The runtime provides `pony_alloc` and `pony_alloc_final` (declared in `packages/builtin/builtin.pony`, lines 17-18). These are the C functions that allocate objects on the Pony heap. The compiler generates calls to these through the type's allocator function (genfun.c, `genfun_allocator`, line 693).

---

## How Packages Call C Libraries

### The `net` package (OpenSSL)

The `net` package demonstrates a typical C library integration:

**Library directives** (`packages/net/_ssl_init.pony`):
```pony
use "lib:ssl"
use "lib:crypto"
```

These tell the compiler to link against `libssl` and `libcrypto`. On Windows, additional libraries are declared in `ssl_context.pony`:
```pony
use "lib:crypt32" if windows
use "lib:cryptui" if windows
use "lib:bcrypt" if windows
```

The `if windows` guard means these are only added when compiling for Windows.

**FFI declarations** (`packages/net/x509.pony`):
```pony
use @X509_get_subject_name[Pointer[_X509Name]](cert: Pointer[X509])
use @X509_NAME_get_text_by_NID[I32](name: Pointer[_X509Name], nid: I32,
  buf: Pointer[U8], buflen: I32)
use @GENERAL_NAME_free[None](name: Pointer[_GeneralName])
```

These declare OpenSSL's C functions with Pony types. Note:
- `_X509Name` and `X509` are opaque types (defined as `class _X509Name` or `primitive X509` with no fields). They map to `Pointer[None]` at the C level.
- `Pointer[U8]` is used for C `char*` / `unsigned char*`.
- `I32` maps to C `int`.
- `None` return type maps to C `void`.

**Runtime FFI** (`packages/net/dns.pony`):
```pony
use @pony_os_addrinfo[Pointer[U8]](family: U32, host: Pointer[U8] tag, ...)
use @freeaddrinfo[None](addr: Pointer[None] tag)
```

Some functions are Pony runtime functions (`pony_os_*`), others are direct C library calls (`freeaddrinfo`). Both are declared the same way.

### The `use "lib:foo"` directive

When the compiler sees `use "lib:ssl"`, it calls `use_library` (src/libponyc/pkg/program.cc, line 290). This function:

1. Validates the library name (no shell metacharacters).
2. Adds it to the program's `libs` list (line 307).
3. Later, `program_lib_build_args` (line 343) converts the list into linker arguments: `-lssl` on Unix, `ssl.lib` on Windows.

The library names are accumulated in `program_t::libs` (program.cc, line 111) and turned into linker arguments by `program_lib_build_args` or `program_lib_build_args_embedded`.

---

## The Linker

### Architecture

`ponyc` is a multi-process compiler. The driver (`ponyc`) spawns compiler processes (`ponyc-compiler`). Each compiler process compiles one package and produces LLVM bitcode. The final link is done by `ponylink`, a standalone LLD wrapper.

### ponylink (src/ponylink/main.cc)

`ponylink` is a small C++ program that:

1. Reads an args file (one lld argument per line).
2. Calls `lld::lldMain()` with the arguments.
3. Dispatches to the right linker backend: `elf::link`, `macho::link`, `coff::link`, `mingw::link`, or `wasm::link` (line 318-322).

It also supports a `--ponyc-job` mode (line 275) where it runs as a child process of the compiler, handles signals, cleans up temporary files, and rebuilds macOS dSYM bundles.

### Link job flow

1. The compiler's codegen (`genexe.cc`, `run_link`, line 1725) builds the lld argument list.
2. It writes the arguments to a file (`<exe>.lldargs`).
3. It spawns `ponylink --ponyc-job --args <file> [options]`.
4. `ponylink` reads the args file, calls lld, and produces the executable.
5. After the link, `ponylink` removes temporary files, rebuilds dSYM (macOS), and moves mutation info into place.

### How libraries get linked

The lld arguments include:

- `-L<path>` for each library search path (from `use "path:..."` directives and CLI `-L` flags).
- `-l<name>` for each library (from `use "lib:..."` directives).
- The LLVM bitcode files produced by the compiler.
- C shim objects (from `gencshim`, which compiles `.c` files in the program).
- System libraries (libc, libm, etc.).

The library search paths come from `program_t::libpaths` (program.cc, line 110), populated by `use_path` (line 313). The library names come from `program_t::libs` (line 111), populated by `use_library` (line 90).

### Embedded LLD

On some platforms, `ponyc` can use an embedded LLD instead of spawning `ponylink`. In this mode, `program_lib_build_args_embedded` (program.cc, line 468) builds structured arrays of library paths and names, which are passed directly to the embedded linker. This avoids the process spawn overhead.

---

## Safety Implications

### What the FFI boundary does NOT protect

1. **Type safety**: The compiler checks that Pony types are compatible with the declared C types, but it cannot verify that the C function actually exists, has the right signature, or does what you think it does. A mismatch between the Pony declaration and the actual C function is a runtime error (crash or undefined behavior).

2. **Memory safety**: Once you pass a `Pointer[U8]` to a C function, the C function can do anything with it — read/write out of bounds, free it, etc. The Pony GC cannot track what the C code does with the pointer. This is why `ponyint_gc_native_alias` is called before every FFI call: it tells the GC to be conservative.

3. **Thread safety**: The Pony actor model guarantees no data races between actors. But a C function called via FFI can spawn threads, use global state, or do anything else. The compiler cannot verify C thread safety.

4. **Lifecycle**: If a C function stores a pointer to a Pony object and uses it after the Pony object is collected, you get a use-after-free. The `\noalloc\` annotation helps here: a `noalloc` method cannot contain FFI calls, preventing allocation-during-FFI issues.

### What the FFI boundary DOES protect

1. **Argument types**: The compiler checks that arguments are subtypes of the declared parameter types. You can't pass an `I32` where a `Pointer[U8]` is expected.

2. **Return types**: The compiler checks that the return type matches what the call site expects.

3. **No-alloc**: Methods marked `\noalloc\` cannot contain FFI calls, preventing allocation during FFI (which could trigger GC while C code holds pointers).

4. **Variadic args**: The compiler handles variadic C functions (detected by `...` in the declaration) correctly.

5. **Pointer casting**: The `Pointer[None]` -> `void*` mapping is explicit and checked. You can't accidentally pass a typed pointer where a `void*` is expected without going through `Pointer[None]`.

---

## Open Questions

1. **How does the compiler know which C functions are safe to call from multiple actors?** The answer is: it doesn't. The FFI boundary is inherently unsafe. The programmer is responsible for ensuring C function thread safety.

2. **What happens if two packages declare the same FFI function with different signatures?** The compiler checks for conflicts in `gen_ffi` (gencall.c, line 2415-2528). If two modules declare the same FFI function with incompatible types, it reports an error.

3. **How are C struct types handled across the FFI boundary?** Pony structs map to LLVM structs. When passed by value (with `\by_value\`), a thunk function is generated. When passed by pointer, the struct is just a pointer to the LLVM struct.

4. **What is the performance cost of the FFI boundary?** The FFI call itself is a direct LLVM call instruction — no overhead beyond the call. The `ponyint_gc_native_alias` call before each FFI call adds a small cost (a function call to the runtime). The main cost is that the GC must be conservative about collecting objects that might be referenced by C code.

5. **How does the compiler handle C functions that return structs by value?** Through the `\by_value\` annotation and thunk generation. The thunk has a fixed signature that matches the C function's actual calling convention, and the compiler generates code to call the thunk and handle the struct return.