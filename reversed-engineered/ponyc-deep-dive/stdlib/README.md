# Pony Standard Library Deep Dive

Source: [ponylang/ponyc `main` branch](https://github.com/ponylang/ponyc), fetched 2026-12-17.
All line numbers refer to the files as they exist on `main` at the time of writing.

---

## Overview

The Pony standard library lives in `packages/` inside the ponyc compiler repository. It is not a separate set of repositories — it ships with the compiler. The `use` directive in Pony resolves to a package within this directory (or a library path). There are 43 packages total (plus a `stdlib` test-runner package). The library is organized into clear layers:

1. **builtin** — The foundation. Types the compiler special-cases, FFI declarations into the runtime, and the basic types everything else builds on.
2. **Collections** — HashMap, HashSet, List, Range, RingBuffer, Flags, Sort, and persistent data structures (Vec, Map, Set, List).
3. **net** — TCP, UDP, TLS/SSL networking built on the runtime's ASIO event loop.
4. **Supporting packages** — files, process, time, buffered, json, cli, crypto, encode, itertools, promises, constrained_types, debug, term, signals, format, random, uri, strings, capsicum.

The library has a strong design philosophy: the type system enforces safety at compile time, errors are values (not exceptions), capabilities are tracked through the type system, and the `use` directive is the only module system.

---

## The Builtin Package (The Foundation)

**Location:** `packages/builtin/` (34 files)

The builtin package is the bedrock of the entire standard library. Its package docstring (`packages/builtin/builtin.pony`, L1–13) states its purpose precisely:

> 1. Types the compiler needs to know exist, such as None.
> 2. Types with "magic" internal workings that must be supplied directly by the compiler, such as U32.
> 3. Any types needed by others in builtin.

Every type defined here is automatically in scope for every Pony source file — no `use` directive needed.

### How the Compiler Special-Cases These Types

The builtin package uses two mechanisms that are unique to it:

**1. FFI declarations (`use @name`)** — These declare C function signatures that link directly into the Pony runtime (libponyrt) or system libraries. They are not Pony code; they are declarations the compiler uses to generate FFI calls. For example, `packages/builtin/builtin.pony` (L15–24):

```pony
use @pony_ctx[Pointer[None]]()
use @pony_alloc[Pointer[U8]](ctx: Pointer[None], size: USize)
use @pony_alloc_final[Pointer[U8]](ctx: Pointer[None], size: USize)
use @pony_exitcode[None](code: I32)
use @pony_get_exitcode[I32]()
use @pony_triggergc[None](ctx: Pointer[None])
use @ponyint_hash_block[USize](ptr: Pointer[None] tag, size: USize)
use @ponyint_hash_block64[U64](ptr: Pointer[None] tag, size: USize)
```

These are the runtime's memory allocator, exit code, GC trigger, and hash functions. The `@name[ReturnType](args)` syntax is the FFI declaration. The compiler generates a direct C call to these symbols.

**2. `compile_intrinsic`** — This keyword tells the compiler to replace the method body with a compiler-generated implementation. It is used for pointer arithmetic, type conversions, and platform detection. For example, every method on `Pointer[A]` (`packages/builtin/pointer.pony`) is `compile_intrinsic`:

```pony
struct Pointer[A]
  new create() => compile_intrinsic          // null pointer
  new _alloc(len: USize) => compile_intrinsic // allocate
  fun _apply(i: USize): this->A => compile_intrinsic  // dereference
  fun _offset(n: USize): this->Pointer[A] => compile_intrinsic  // pointer arithmetic
  fun tag usize(): USize => compile_intrinsic  // convert to integer
  fun tag is_null(): Bool => compile_intrinsic  // null check
```

The same pattern appears in `Platform` (`packages/builtin/platform.pony`, L1–26) where `linux()`, `windows()`, `osx()`, `x86()`, `arm()`, `bigendian()`, `debug()` etc. are all `compile_intrinsic` — the compiler resolves them at compile time based on the target.

### Primitive Types: I8, U8, I32, U64, USize, etc.

The integer primitives are defined in two files:

- `packages/builtin/signed.pony` (946 lines) — I8, I16, I32, I64, I128, ILong, ISize
- `packages/builtin/unsigned.pony` (902 lines) — U8, U16, U32, U64, U128, ULong, USize

Each primitive implements the `SignedInteger` or `UnsignedInteger` trait. The arithmetic operations (add, sub, mul, div, mod, etc.) are defined on the traits and specialized per type. The primitives use LLVM intrinsics for overflow-checked arithmetic:

```pony
// packages/builtin/signed.pony, L1–5
use @"llvm.sadd.with.overflow.i8"[(I8, Bool)](a: I8, b: I8)
use @"llvm.sadd.with.overflow.i16"[(I16, Bool)](a: I16, b: I16)
use @"llvm.sadd.with.overflow.i32"[(I32, Bool)](a: I32, b: I32)
use @"llvm.sadd.with.overflow.i64"[(I64, Bool)](a: I64, b: I64)
use @"llvm.sadd.with.overflow.i128"[(I128, Bool)](a: I128, b: I128)
```

The `*c` methods (e.g., `addc`, `subc`, `mulc`, `divc`) return `(value, overflow_bool)` tuples. The `_arithmetic.pony` file (195 lines) contains the shared implementations for floor division, modulo, and checked arithmetic, with edge-case handling for `min_value / -1` overflow.

The `real.pony` file (726 lines) defines the type alias hierarchy:

```pony
type Number is (Int | Float)
type Int is (Signed | Unsigned)
```

And the `_ArithmeticConvertible` trait (L1–100+) provides `compile_intrinsic` conversions between all numeric types (i8, u8, i32, f64, etc.).

Float types (F32, F64) are in `packages/builtin/float.pony` (594 lines). They use LLVM intrinsics for math operations (`llvm.fabs.f32`, `llvm.sqrt.f64`, `llvm.exp.f64`, etc.) and C library functions (`cbrt`, `frexp`, `ldexp`) where LLVM doesn't have an intrinsic. The `Float` type alias is `(F32 | F64)`.

### Bool and None

- `packages/builtin/bool.pony` (13 lines): `primitive Bool is Stringable` with `eq`, `ne`, `op_and`, `op_or`, `op_xor`, `op_not`, and `string()` returning "true"/"false".
- `packages/builtin/none.pony` (4 lines): `primitive None is Stringable` with `string()` returning "None". None is the unit type — it represents the absence of a value, analogous to Rust's `()` or Haskell's `()`.

### Pointer[A]

`packages/builtin/pointer.pony` (157 lines) defines `struct Pointer[A]` — a raw memory pointer. Key design points:

- **It's a `struct`**, not a class. Struct values carry no per-value runtime type information, so `Pointer[A]` cannot be a member of a union or intersection type, or a subtype of any trait or interface (L4–7 docstring).
- **Most methods are private** (prefixed with `_`) to maintain memory safety. The only public methods are `usize()`, `is_null()`, `eq`, `lt`, `hash`, `hash64`.
- **`_alloc`, `_realloc`, `_apply`, `_update`, `_offset`, `_insert`, `_delete`, `_copy_to`** are the core memory operations, all `compile_intrinsic`.
- **`_min_alloc()`** (L76–84) returns how many elements fill the runtime allocator's minimum block. String and Array use this as a capacity floor to avoid pointless reallocations.
- **`_tag_offset(n)`** (L68–74) returns a `tag` pointer that can point past the allocation. The docstring warns: "A pointer past the allocation must never leave builtin."

### NullablePointer[A]

`packages/builtin/nullable_pointer.pony` (36 lines) encodes a possibly-null type for C FFI. It should only be used for structs that need to be passed to/from C. For non-struct optional types, use the union type `(A | None)`.

### String

`packages/builtin/string.pony` (1772 lines) is one of the largest files in the stdlib. `class val String is (ResizableSeq[U8] & Comparable[String box] & Stringable)` — it's a `val` (immutable, shareable) class that implements three interfaces.

**Internal representation** (L46–48):
```pony
var _size: USize      // number of bytes
var _alloc: USize     // allocated capacity (including null terminator slot)
var _ptr: Pointer[U8] // pointer to the byte data
```

String is null-terminated. The `_alloc` field includes space for the null terminator. `is_null_terminated()` (L268–274) checks if there's a null byte just past the populated bytes.

**Key constructors:**
- `new create(len: USize = 0)` — empty string with space for len bytes
- `new val from_array(data: Array[U8] val)` — reuses the array's pointer (no copy)
- `new iso from_iso_array(data: Array[U8] iso)` — same, consuming the array
- `new from_cpointer(str, len, alloc)` — wraps a C pointer without copying
- `new from_cstring(str)` — wraps a null-terminated C string
- `new copy_cstring(str)` — copies a C string into a new allocation
- `new from_utf32(value: U32)` — encodes a single Unicode code point

**Memory management:**
- `reserve(len)` (L211–224) — grows the allocation using `next_pow2()` for the new size, with a minimum of `Pointer[U8]._min_alloc()`.
- `compact()` (L226–241) — asks the GC to reclaim unused space by allocating a smaller buffer and copying.
- `recalc()` (L243–254) — recalculates string length after FFI modification by scanning for the null terminator.

**Operations:**
- `apply(i: USize): U8 ?` — partial index access (raises if out of bounds)
- `find(s, offset, nth): ISize ?` — substring search, partial
- `substring(from, to): String iso^` — allocates a new string
- `trim(from, to): String val` — shares memory with the original (no copy)
- `trim_in_place(from, to)` — modifies in place, adjusts the pointer
- `chop(split_point): (String iso^, String iso^)` — splits in place, returns two isolated strings sharing the original allocation
- `push(value: U8)` / `pop(): U8 ?` / `unshift(value: U8)` / `shift(): U8 ?` — stack/queue operations
- `append(seq, offset, len)` — appends from a ReadSeq, with a fast path for String/Array[U8] using `_copy_to`
- `split(delim, n): Array[String] iso^` — splits by any character in delim
- `split_by(delim, n): Array[String] iso^` — splits by the exact delimiter string
- `replace(from, to, n): USize` — replace occurrences, returns count
- `compare(that): Compare` — lexical comparison
- `eq(that): Bool` — uses `@memcmp` for comparison
- `hash(): USize` / `hash64(): U64` — uses `@ponyint_hash_block` / `@ponyint_hash_block64`

**UTF-8 handling:**
- `utf32(offset: ISize): (U32, U8) ?` — decodes a UTF-8 code point at an offset, returning the code point and byte length. Handles overlong encodings, surrogate pairs, and invalid bytes by returning 0xFFFD (replacement character).
- `codepoints(from, to): USize` — counts Unicode code points in a range
- `runes(): StringRunes^` — iterator over code points
- `_UTF32Encoder` primitive (L1729–1772) — encodes a U32 code point into UTF-8 bytes

**FFI used by String:**
```pony
use @memcmp[I32](dst: Pointer[None] tag, src: Pointer[None] tag, len: USize)
use @memset[Pointer[None]](dst: Pointer[None], set: U32, len: USize)
use @memmove[Pointer[None]](dst: Pointer[None], src: Pointer[None], len: USize)
use @strtof[F32](nptr: Pointer[U8] tag, endptr: Pointer[Pointer[U8] box] ref)
use @strtod[F64](nptr: Pointer[U8] tag, endptr: Pointer[Pointer[U8] box] ref)
use @pony_os_clear_errno[None]()
use @pony_os_errno[I32]()
```

### Array[A]

`packages/builtin/array.pony` (1026 lines). `class Array[A] is ResizableSeq[A]` — contiguous, resizable memory.

**Internal representation** (L88–90):
```pony
var _size: USize
var _alloc: USize
var _ptr: Pointer[A]
```

**Memory allocation strategy** (L56–86 docstring): Space allocated is the next power of 2 of the requested number, with a lower bound of the larger of 8 elements and the number that fills the runtime allocator's minimum block (32 bytes). For `Array[U8]`, the minimum space is 32. For `Array[U64]`, it's 8.

**Key methods:**
- `create(len: USize = 0)` — creates with space for len elements
- `apply(i: USize): this->A ?` — partial index access
- `update(i: USize, value: A): A^ ?` — replaces element, returns previous
- `push(value: A)` / `pop(): A^ ?` — stack operations
- `unshift(value: A)` / `shift(): A^ ?` — queue operations
- `insert(n: USize, value: A)` — inserts at index, shifting elements right
- `delete(n: USize): A^ ?` — deletes at index, shifts elements left
- `truncate(len: USize)` — truncates to len elements
- `clear()` — removes all elements
- `compact()` — asks GC to reclaim unused space
- `space(): USize` — capacity without reallocation
- `size(): USize` — current element count
- `cpointer(): Pointer[A] tag` — C-compatible pointer
- `from_cpointer(ptr, len, alloc)` — wraps a C array without copying
- `values(): ArrayValues[A, this->Array[A]]^` — iterator
- `clone(): Array[this->A!]^` — shallow copy
- `concat(iter, offset, len)` — append from iterator
- `append(seq, offset, len)` — append from ReadSeq

**Iterators:** `ArrayKeys`, `ArrayValues`, `ArrayPairs` (L969–1026) — standard iterator classes for key, value, and pair traversal.

### Seq, ResizableSeq, ReadSeq, Iterator

These are the interface hierarchy for sequences:

- `interface Seq[A]` (`packages/builtin/seq.pony`, 30 lines) — fixed-size sequence with `size()`, `apply(i): this->A ?`, `update(i, value): A^ ?`, `values()`
- `interface ResizableSeq[A]` (`packages/builtin/resizable_seq.pony`, 87 lines) — adds `reserve`, `clear`, `push`, `pop`, `unshift`, `shift`, `append`, `concat`, `truncate`
- `interface box ReadSeq[A]` (`packages/builtin/read_seq.pony`, 28 lines) — read-only view: `size()`, `apply(i)`, `values()`
- `interface Iterator[A]` (`packages/builtin/iterator.pony`, 87 lines) — `has_next(): Bool`, `next(): A ?`

The `?` on `next()` means the method is partial — it can raise an error. This is Pony's error handling: partial functions return a result or raise.

### Env

`packages/builtin/env.pony` (105 lines). `class val Env` is the program's entry point environment:

```pony
let root: AmbientAuth        // The root capability
let input: InputStream       // Stdin as an actor
let out: OutStream           // Stdout
let err: OutStream           // Stderr
let args: Array[String] val  // Command line arguments
let vars: Array[String] val  // Environment variables
let exitcode: {(I32)} val    // Sets the exit code
```

The `_create` constructor (L40–56) is called by the runtime before Main is created. It sets up AmbientAuth, stdout/stderr via FFI (`@pony_os_stdout_setup`, `@pony_os_stderr_setup`), and parses argv/envp into String arrays.

### AmbientAuth

`packages/builtin/ambient_auth.pony` (17 lines). `primitive AmbientAuth` is the root capability. Every authority hierarchy in the stdlib starts here. It's a token type — the constructor `new _create()` does nothing (`None`). Its power comes from the type system: only code that has an `AmbientAuth` (or a capability derived from it) can access certain resources.

### OutStream, InputStream, StdStream, Stdin

- `interface tag OutStream` (`packages/builtin/std_stream.pony`, L18–36) — `be print(data)`, `be write(data)`, `be printv(data)`, `be writev(data)`, `be flush()`. All are behaviors (async).
- `actor StdStream` (L44–109) — implements OutStream for stdout/stderr using `@pony_os_std_print` and `@pony_os_std_write`.
- `interface tag InputStream` (`packages/builtin/stdin.pony`, L22–33) — `be apply(notify, chunk_size)`, `be dispose()`.
- `actor Stdin is AsioEventNotify` (L35–215) — reads stdin asynchronously via ASIO events.

### AsioEvent

`packages/builtin/asio_event.pony` (81 lines). `type AsioEventID is Pointer[AsioEvent] tag` — the event handle is a pointer. `trait tag AsioEventNotify` has `be _event_notify(event, flags, arg)`. The `AsioEvent` primitive provides flag constants: `read()` (1<<0), `write()` (1<<1), `timer()` (1<<2), `signal()` (1<<3), `proc()` (1<<5), `pipe()` (1<<6), `oneshot()` (1<<8).

### DisposableActor

`packages/builtin/disposable_actor.pony` (6 lines). `interface tag DisposableActor` with `be dispose()`. Used for asynchronous disposal of actors.

### Stringable

`packages/builtin/stringable.pony` (9 lines). `interface box Stringable` with `fun string(): String`. Anything that can be converted to a string implements this.

### Compare, Equatable, Comparable

`packages/builtin/compare.pony` (41 lines). Defines `Less`, `Equal`, `Greater` primitives and the `Compare` type alias. `interface HasEq[A]` with `eq`. `interface Equatable[A]` with `eq`/`ne`. `interface Comparable[A]` extending Equatable with `lt`, `le`, `ge`, `gt`, `compare`.

---

## Collections

**Location:** `packages/collections/` (13 files + `persistent/` subdirectory)

### HashMap

`packages/collections/map.pony` (583 lines). `class HashMap[K, V, H: HashFunction[K] val]` — a Robin Hood linear probing hash map.

**Key design:**
- The hash function `H` is a type parameter, making the map polymorphic over hashing strategy.
- Two type aliases at the top: `Map[K, V]` uses `HashEq[K]` (structural equality), `MapIs[K, V]` uses `HashIs[K]` (identity equality).
- Internal storage: `var _array: Array[((K, V) | _MapEmpty)]` — an array of tuples or empty markers.
- Resize at load factor 0.75, doubling space each time.
- Initial preallocation defaults to 6 elements (L23).

**Key methods:**
- `apply(key: box->K!): this->V ?` — lookup, partial (raises if not found)
- `update(key, value): (V^ | None)` — insert or update, returns old value or None
- `upsert(key, value, f): V!` — insert or update with a combine function
- `insert(key, value): V!` — insert, raises if key exists
- `insert_if_absent(key, value): V!` — insert only if absent
- `remove(key): (K^, V^) ?` — remove, returns key and value
- `get_or_else(key, alt): this->V` — lookup with default
- `contains(k): Bool` — check existence
- `add[H2](hash_fn)` / `sub[H2](key)` — change the hash function
- `compact()` — reclaim unused space
- `clone[H2]()` — deep copy with optional new hash function

**Robin Hood hashing** (L372–443): The `_robin_insert` method implements Robin Hood linear probing — when inserting, if the probe distance of the existing element is less than the new element's, they swap (the "rich" element gives its spot to the "poor" one). This reduces variance in probe lengths.

### HashSet

`packages/collections/set.pony` (334 lines). `class HashSet[A, H: HashFunction[A!] val]` — built on top of `HashMap[A!, A, H]`. A set is a map where the value is an alias of the key type.

**Key methods:** `set(value)`, `unset(value)`, `extract(value)`, `contains(value)`, `union`, `intersect`, `difference`, `remove`, `add`, `sub`, `op_or`, `op_and`, `op_xor`, `without`, `clone`, `eq`, `lt`, `le`, `gt`, `ge`.

### List

`packages/collections/list.pony` (944 lines). `class List[A] is ResizableSeq[A]` — a doubly linked list.

**Structure:** Uses `ListNode[A]` nodes with `_previous` and `_next` links. The list maintains `_head` and `_tail` references.

**Key methods:** `push`, `pop`, `unshift`, `shift`, `prepend_node`, `append_node`, `append_list`, `prepend_list`, `remove(i)`, `head()`, `tail()`, `map`, `flat_map`, `filter`, `fold`, `every`, `exists`, `partition`, `drop`, `take`, `take_while`, `reverse`, `contains`, `nodes()`, `values()`.

The list provides a full functional programming API (map, filter, fold, partition) alongside the imperative operations.

### Range

`packages/collections/range.pony` (129 lines). `class Range[A: (Real[A] val & Number)] is Iterator[A]` — a bounded numeric sequence. Two constructors: `till` (exclusive) and `through` (inclusive). Direction is inferred from the arguments.

### RingBuffer

`packages/collections/ring_buffer.pony` (79 lines). `class RingBuffer[A]` — fixed-size ring buffer. Size is rounded up to the next power of 2 for efficient modulo via bitwise AND.

### Sort

`packages/collections/sort.pony` (127 lines). `primitive Sort[A: Seq[B] ref, B: Comparable[B] #read]` — introsort: dual-pivot quicksort with heapsort fallback when recursion depth exceeds O(log n). In-place sorting.

### HashFunction

`packages/collections/hash_function64.pony` (133 lines). Defines the hashing interface hierarchy:
- `interface Hashable` with `hash(): USize`
- `interface Hashable64` with `hash64(): U64`
- `interface val HashFunction[A]` with `hash(x)` and `eq(x, y)`
- `interface val HashFunction64[A]` with `hash64(x)` and `eq(x, y)`
- `primitive HashEq[A]` — structural equality via `hash()` and `eq()`
- `primitive HashIs[A]` — identity equality via `is` operator
- `primitive HashByteSeq` — for ByteSeq types

### Flags

`packages/collections/flag.pony` (195 lines). `class Flags[A: Flag[B] val, B: (Unsigned & Integer[B] val) = U64]` — a set of single-bit flags. Flags are primitives with a `value()` method returning the bit pattern. Supports `set`, `unset`, `flip`, `union`, `intersect`, `difference`, `remove`, `add`, `sub`, `op_or`, `op_and`, `op_xor`, `without`.

### Persistent Data Structures

**Location:** `packages/collections/persistent/` (11 files)

These are immutable (val) data structures with structural sharing, based on Hash Array Mapped Tries (HAMT). They are used by the JSON package and anywhere else where immutable data is needed.

- **Vec** (`persistent/vec.pony`, 306 lines) — persistent vector based on Phil Bagwell's HAMT. `class val Vec[A: Any #share]`. Operations: `update`, `insert`, `delete`, `remove`, `push`, `pop`, `concat`, `find`, `contains`, `slice`, `reverse`. Each operation returns a new Vec with structural sharing — unchanged subtrees are shared.
- **Map** (`persistent/map.pony`) — persistent hash map
- **Set** (`persistent/set.pony`) — persistent set
- **List** (`persistent/list.pony`) — persistent list

The persistent collections are the foundation for the JSON package's immutable JSON values.

---

## The Net Package (Network I/O)

**Location:** `packages/net/` (60+ files)

The net package is the most architecturally complex package in the stdlib. It separates connection logic from actor scheduling: the I/O state machine lives in plain classes that your actor delegates to.

### Architecture Overview

The net package has three layers:

1. **Backend traits** (`TCPBackend`, `AsioBackend`) — abstract the runtime's socket and ASIO operations. `RuntimeBackend` and `RuntimeAsio` are the production implementations. Test code can substitute fakes.

2. **Connection classes** (`TCPConnection`, `TCPListener`, `UDPSocket`, etc.) — the I/O state machines. These are plain classes (not actors) that manage socket state, read/write buffers, TLS state, timers, and backpressure. They are driven by ASIO events.

3. **Actor traits** (`TCPConnectionActor`, `TCPListenerActor`, etc.) — the actor layer that your code implements. These traits receive ASIO event notifications and delegate to the connection classes. They also provide the lifecycle callbacks (`_on_received`, `_on_connected`, `_on_closed`, etc.).

### ASIO Integration

The Pony runtime uses ASIO (Asynchronous I/O) for event-driven I/O. The integration works through:

- `AsioEventID` — a pointer to an ASIO event object (`type AsioEventID is Pointer[AsioEvent] tag`)
- `AsioEventNotify` trait — actors implement this to receive event notifications via `be _event_notify(event, flags, arg)`
- `PonyAsio` primitive (`packages/net/pony_asio.pony`, 57 lines) — wrappers for the runtime's `pony_asio_event_*` FFI functions: `create_event`, `destroy`, `event_fd`, `get_disposable`, `resubscribe_read/write`, `set_readable/unreadable/writeable/unwriteable`, `create_timer_event`, `set_timer`, `unsubscribe`

The `AsioBackend` trait (`packages/net/asio_backend.pony`, 77 lines) abstracts these operations:
```pony
trait ref AsioBackend
  fun ref create_event(the_actor: AsioEventNotify, fd: U32): AsioEventID
  fun ref destroy(event: AsioEventID)
  fun ref unsubscribe(event: AsioEventID)
  fun ref resubscribe_read(event: AsioEventID)
  fun ref resubscribe_write(event: AsioEventID)
  fun ref create_timer_event(the_actor: AsioEventNotify, nsec: U64): AsioEventID
  fun ref set_timer(event: AsioEventID, nsec: U64)
  fun ref set_readable(event: AsioEventID)
  fun ref set_unreadable(event: AsioEventID)
  fun ref set_writeable(event: AsioEventID)
  fun ref set_unwriteable(event: AsioEventID)
  fun ref event_fd(event: AsioEventID): U32
  fun ref get_disposable(event: AsioEventID): Bool
```

`RuntimeAsio` (`packages/net/runtime_asio.pony`, 49 lines) delegates every operation to `PonyAsio`.

### TCPBackend

`packages/net/tcp_backend.pony` (115 lines) defines the TCP operations:
```pony
trait ref TCPBackend
  fun ref listen(the_actor: AsioEventNotify, host: String, port: String, ip_version: IPVersion): AsioEventID
  fun ref accept(event: AsioEventID): I32
  fun ref close(fd: U32)
  fun ref connect(the_actor: AsioEventNotify, host: String, port: String, from: String, ip_version: IPVersion, max_events: U32, out_events: Pointer[AsioEventID])
  fun ref keepalive(fd: U32, secs: U32)
  fun ref peername(fd: U32, ip: NetAddress tag): Bool
  fun ref receive(event: AsioEventID, buf: Pointer[U8], size: USize): (USize, I32)
  fun ref shutdown(fd: U32)
  fun ref sockname(fd: U32, ip: NetAddress tag): Bool
  fun ref sendv(event: AsioEventID, bufs: Pointer[...], count: U32): (USize, I32)
  fun is_socket_connected(fd: U32): Bool
  fun ref writev_max(): I32
```

`RuntimeBackend` (`packages/net/runtime_backend.pony`, 253 lines) implements this using FFI calls to the runtime:
```pony
use @pony_os_accept[I32](event: AsioEventID)
use @pony_os_connect_tcp[U32](the_actor: AsioEventNotify, host: Pointer[U8] tag, ...)
use @pony_os_listen_tcp[AsioEventID](the_actor: AsioEventNotify, host: Pointer[U8] tag, port: Pointer[U8] tag)
use @pony_os_keepalive[None](fd: U32, secs: U32)
// ... and more
```

### TCPConnection

`packages/net/tcp_connection.pony` (2079 lines) — the largest file in the net package. This is the I/O state machine for a TCP connection.

**State machine:** The connection uses a state pattern with `_ConnectionState` subclasses. The state is stored in `var _state: _ConnectionState[TCP, Asio] ref`. States include connecting, connected, SSL handshaking, TLS upgrading, shutting down, etc.

**Key fields:**
```pony
var _tcp: TCP = TCP                    // TCP backend
var _asio: Asio = Asio                 // ASIO backend
var _state: _ConnectionState[TCP, Asio] ref = _ConnectionNone[TCP, Asio]
var _shutdown: Bool = false
var _throttled: Bool = false
var _readable: Bool = false
var _writeable: Bool = false
var _muted: Bool = false
var _inflight_events: Array[AsioEventID] = Array[AsioEventID]  // Happy Eyeballs
var _fd: U32 = -1
var _event: AsioEventID = AsioEvent.none()
var _spawned_by: (TCPListenerActor[TCP, Asio] | None) = None
```

**Four constructors:**
- `client(auth, host, port)` — outbound TCP connection
- `server(auth, fd)` — accepted server connection
- `ssl_client(auth, host, port, ssl_ctx, hostname)` — outbound TLS connection
- `ssl_server(auth, fd, ssl_ctx)` — accepted TLS connection

**Key operations:**
- `send(data: (ByteSeq | ByteSeqIter)): SendResult` — sends data, returns result
- `close()` — graceful shutdown (sends pending data, then closes)
- `hard_close()` — immediate teardown
- `start_tls(ssl_ctx, host)` — upgrades plaintext connection to TLS
- `idle_timeout(duration)` — sets idle timeout
- `set_timer(duration)` / `cancel_timer(token)` — user timers
- `set_read_buffer_minimum(new_min)` / `resize_read_buffer(size)` — read buffer management
- `buffer_until(qty)` — controls read buffer behavior
- `mute()` / `unmute()` — pause/resume reading
- `keepalive(secs)` — TCP keepalive
- `set_nodelay(state)` — TCP_NODELAY
- `local_address()` / `remote_address()` — socket addresses
- `getsockopt` / `setsockopt` — raw socket options

**Read loop:** The `_read()` method (L1249–1325) reads from the socket into a buffer, then calls `_next_message()` (L1154–1189) which dispatches to the lifecycle event receiver's `_on_received`. The read loop uses `ReadAction` (`KeepReading` or `YieldReading`) to control flow — `YieldReading` pauses the read loop to give other actors a turn.

**Backpressure:** The connection manages backpressure via `_apply_backpressure()` and `_release_backpressure()` (L1374–1408). When the read buffer is full, it unsubscribes from read events. When the buffer has space, it resubscribes.

**SSL/TLS:** The connection handles TLS through the `SSL` class (`packages/net/ssl.pony`, 586 lines), which wraps OpenSSL's `SSL` object. The `_ssl_poll` method (L1694) drives the TLS handshake by reading/writing through BIO (Basic I/O) objects. The connection supports both `start_tls` (upgrade existing connection) and direct SSL constructors.

### TCPListener

`packages/net/tcp_listener.pony` (170 lines). Manages the listening socket, accept loop, and connection limit.

**Key fields:**
```pony
var _tcp: TCP = TCP
var _asio: Asio = Asio
let _host: String
let _port: String
let _limit: (MaxSpawn | None)  // connection limit
let _ip_version: IPVersion
var _open_connections: U32 = 0
var _paused: Bool = false
var _event: AsioEventID = AsioEvent.none()
var _fd: U32 = -1
var _listening: Bool = false
```

**Key methods:** `create(auth, host, port, enclosing, ip_version, limit)`, `close()`, `local_address()`, `_event_notify()`, `_accept()`, `_at_connection_limit()`, `_connection_closed()`.

The accept loop (`_accept()`, L110–143) accepts connections in a loop, creating a new `TCPConnection` for each and registering the spawner (the listener actor) for lifecycle notifications.

### Actor Traits

**TCPConnectionActor** (`packages/net/tcp_connection_actor.pony`, 47 lines):
```pony
trait tag TCPConnectionActor[TCP: TCPBackend ref = RuntimeBackend,
  Asio: AsioBackend ref = RuntimeAsio] is AsioEventNotify
  fun ref _connection(): TCPConnection[TCP, Asio]
  be dispose()  // calls hard_close()
  be _event_notify(event: AsioEventID, flags: U32, arg: U32)
  be _read_again()
  be _register_spawner(listener: TCPListenerActor[TCP, Asio])
  be _notify_send_failed(token: SendToken)
  be _finish_initialization()
```

**TCPListenerActor** (`packages/net/tcp_listener_actor.pony`, 52 lines):
```pony
trait tag TCPListenerActor[TCP: TCPBackend ref = RuntimeBackend,
  Asio: AsioBackend ref = RuntimeAsio] is AsioEventNotify
  fun ref _listener(): TCPListener[TCP, Asio]
  fun ref _on_accept(fd: U32): TCPConnectionActor[TCP, Asio] ?
  fun ref _on_closed()
  fun ref _on_listen_failure()
  fun ref _on_listening()
  be dispose()
  be _event_notify(event: AsioEventID, flags: U32, arg: U32)
  be _connection_closed()
  be _finish_initialization()
```

### Lifecycle Event Receivers

The net package defines lifecycle event receiver traits for client and server connections:

- `ClientLifecycleEventReceiver` — `_on_connected`, `_on_connection_failure`, `_on_received`, `_on_send_accepted`, `_on_sent`, `_on_send_failed`, `_on_throttled`, `_on_unthrottled`, `_on_closed`, `_on_tls_ready`, `_on_tls_failure`, `_on_idle_timeout`, `_on_timer`, etc.
- `ServerLifecycleEventReceiver` — `_on_accepted`, `_on_received`, `_on_send_accepted`, `_on_sent`, `_on_send_failed`, `_on_throttled`, `_on_unthrottled`, `_on_closed`, `_on_start_failure`, `_on_tls_ready`, `_on_tls_failure`, `_on_idle_timeout`, `_on_timer`, etc.

### ReadAction

`packages/net/read_action.pony` (19 lines):
```pony
primitive KeepReading   // continue the read loop
primitive YieldReading  // pause the read loop, resume next scheduler turn
type ReadAction is (KeepReading | YieldReading)
```

### Auth Hierarchy

`packages/net/auth.pony` (58 lines) defines the authority chain:
```
AmbientAuth
  └── NetAuth
        ├── TCPAuth
        │     ├── TCPListenAuth  (for TCPListener)
        │     └── TCPConnectAuth (for TCPConnection client)
        │           └── TCPServerAuth (for accepted connections)
        ├── DNSAuth
        └── UDPAuth
```

Each authority is a primitive with a `new create(from: ...)` constructor that takes the parent authority. This is the principle of least authority in action — you can't create a TCP listener without an authority that grants that specific capability.

### SSL/TLS

**SSLContext** (`packages/net/ssl_context.pony`, 597 lines):
- `class val SSLContext` — wraps OpenSSL's `SSL_CTX`
- Constructors: `create()`, `client(hostname)`, `server()`
- Configuration: `set_cert`, `set_authority`, `set_ciphers`, `set_client_verify`, `set_server_verify`, `set_verify_depth`, `set_min_proto_version`, `set_max_proto_version`, `allow_tls_v1/v1_1/v1_2`, `alpn_set_resolver`, `alpn_set_client_protocols`
- Uses FFI to OpenSSL: `@SSL_CTX_new`, `@SSL_CTX_free`, `@SSL_CTX_set_options`, `@SSL_CTX_ctrl`, etc.

**SSL** (`packages/net/ssl.pony`, 586 lines):
- `class SSL` — wraps OpenSSL's `SSL` object
- Uses BIO (Basic I/O) memory objects for buffering
- `read(expect)`, `write(data)`, `receive(data)`, `send()`, `close()`, `dispose()`
- Handles handshake via `_kick_handshake()`, `_do_read()`, `_do_write()`
- Supports ALPN (Application-Layer Protocol Negotiation)

**SSL Versions** (`packages/net/ssl_versions.pony`, 73 lines): Primitives for SSL3Version, TLS1Version, TLS1u1Version, TLS1u2Version, TLS1u3Version, DTLS1Version, DTLS1u2Version.

### DNS

`packages/net/dns.pony` (91 lines). `primitive DNS` — synchronous DNS resolution wrapping `getaddrinfo`. Methods: `apply(auth, host, service)`, `ip4(auth, host, service)`, `ip6(auth, host, service)`, `is_ip4(host)`, `is_ip6(host)`.

### NetAddress

`packages/net/net_address.pony` (191 lines). `class val NetAddress is Equatable[NetAddress]` — a socket address. The fields must match the C `sockaddr_in6` layout exactly (L14–28 docstring). Methods: `ip4()`, `ip6()`, `name()`, `port()`, `scope()`, `ipv4_addr()`, `ipv6_addr()`.

### Notifier Module

`packages/net/notifier/` provides a convenience layer over the net package for straightforward TCP/UDP applications. Instead of implementing actor traits yourself, you write a notifier class with callbacks and hand it to a concrete actor.

**TCP notifiers:**
- `ClientTCPConnection` + `ClientTCPConnectionNotify` — client connections
- `ServerTCPConnection` + `ServerTCPConnectionNotify` — server connections
- `TCPListener` + `TCPListenNotify` — listeners

**UDP notifiers:**
- `UDPSocket` + `UDPSocketNotify`
- `ConnectedUDPSocket` + `ConnectedUDPSocketNotify`

The notifier actors (`ServerTCPConnection`, `ClientTCPConnection`) wrap `TCPConnection` and forward lifecycle callbacks to the notifier. The notifier traits define callbacks like `on_received`, `on_connected`, `on_closed`, `on_tls_ready`, `on_idle_timeout`, etc.

---

## Key Packages Survey

### files

**Location:** `packages/files/` (multiple files)

- **File** (`file.pony`, 776 lines) — synchronous file I/O. `class File` with `read(len)`, `read_string(len)`, `print(data)`, `write(data)`, `queue(data)`, `flush()`, `position()`, `size()`, `seek_start()`, `seek_end()`, `seek()`, `sync()`, `datasync()`, `set_length()`, `info()`, `chmod()`, `chown()`, `touch()`, `lines()`. Uses FFI: `@open`, `@read`, `@write`, `@writev`, `@pony_os_lseek`, `@fsync`, `@fdatasync`, `@pony_os_ftruncate`, `@close`.
- **FileErrNo** — error types: `FileOK`, `FileError`, `FileEOF`, `FileBadFileNumber`, `FileExists`, `FilePermissionDenied`.
- **CreateFile** / **OpenFile** primitives — create or open a file, returning `(File | FileErrNo)`.
- **FileInfo** (`file_info.pony`, 135 lines) — file metadata: `mode`, `hard_links`, `device`, `inode`, `size`, `linked_size`, `accessed`, `modified`, `changed`, `permissions`.
- **FileLines** (`file_lines.pony`, 129 lines) — iterator over file lines, using `Reader` from buffered package.
- **FileStream** (`file_stream.pony`, 43 lines) — actor wrapper for async file writes, implements `OutStream`. Syncs on collection.
- **Path** (`path.pony`, 709 lines) — path operations: `is_abs`, `join`, `clean`, `normcase`, `cwd`, `abs`, `rel`, `split`, `base`, `dir`, `ext`, `volume`, `to_os`, `canonical`, `split_list`. All paths use `/` as separator on every platform.

### process

**Location:** `packages/process/` (multiple files)

- **StartProcess** primitive (`process_monitor.pony`, L7–186) — fork+exec (POSIX) or create (Windows) a child process. Returns `ProcessMonitor` or `ProcessError`. Every fallible step happens before the monitor exists.
- **ProcessMonitor** actor (L203–753) — monitors a child process. Implements `AsioEventNotify`. Receives stdout/stderr data, detects exit via native per-platform events (not pipe closing). Methods: `print`, `write`, `printv`, `writev`, `done_writing`, `dispose`, `expect`.
- **ProcessNotify** trait — callbacks: `stdout(process, data)`, `stderr(process, data)`, `failed(process, err)`, `dispose(process)`.
- **ProcessError** (`process_error.pony`, 137 lines) — error types: `ExecveError`, `ExecutableNotFound`, `UnsupportedKernel`, `PipeError`, `ForkError`, `WaitpidError`, `WriteError`, `KillError`, `CapError`, `ChdirError`, `UnknownError`.

### time

**Location:** `packages/time/` (time.pony, 203 lines)

- **Time** primitive — `now(): (I64, I64)` (seconds, nanoseconds), `seconds()`, `millis()`, `micros()`, `nanos()`, `cycles()`, `perf_begin()`, `perf_end()`. Uses `@ponyint_clock_gettime` on Linux/BSD, `@clock_gettime_nsec_np` on macOS, `@QueryPerformanceCounter` on Windows.
- Internal clock types: `_ClockRealtime`, `_ClockMonotonic`, `_ClockUptimeRaw`.

### buffered

**Location:** `packages/buffered/` (buffered.pony, writer.pony, reader.pony)

- **Writer** (`writer.pony`, 297 lines) — builds byte sequences with common encodings. Methods for every integer/float type in both little-endian and big-endian: `u8`, `u16_le`, `u16_be`, `i16_le`, `i16_be`, `u32_le`, `u32_be`, `i32_le`, `i32_be`, `f32_le`, `f32_be`, `u64_le`, `u64_be`, `i64_le`, `i64_be`, `f64_le`, `f64_be`, `u128_le`, `u128_be`, `i128_le`, `i128_be`. Also `write(data)` for raw bytes, `writev(data)` for ByteSeqIter, `done(): Array[ByteSeq] iso^` to get the built message.
- **Reader** (`reader.pony`, 801 lines) — parses typed data from byte sequences. Mirror of Writer: `u8()`, `u16_be()`, `u16_le()`, etc. for all types. Also `block(len)`, `read_until(separator)`, `line(keep_line_breaks)`, `skip(n)`, `peek_*` methods for lookahead. Uses `Reader` internally with a cursor over a contiguous byte sequence.

### json

**Location:** `packages/json/` (multiple files)

All JSON values are `val` (immutable). Construction uses chained method calls with structural sharing via persistent collections.

- **JSONValue** (`json_value.pony`, 4 lines) — type alias: `(JSONObject | JSONArray | String | I64 | F64 | Bool | None)`.
- **JSONObject** (`json_object.pony`, 90 lines) — `class val JSONObject` backed by `pc.Map[String, JSONValue]`. Methods: `apply(key)`, `get_or_else`, `contains`, `size`, `update(key, value)`, `remove(key)`, `keys()`, `values()`, `pairs()`, `print()`, `pretty_print()`.
- **JSONArray** (`json_array.pony`, 79 lines) — `class val JSONArray` backed by `pc.Vec[JSONValue]`. Methods: `apply(i)`, `size`, `update(i, value)`, `push(value)`, `pop()`, `values()`, `pairs()`, `print()`, `pretty_print()`.
- **JSONParser** (`json_parser.pony`, 97 lines) — `primitive JSONParser` with `parse(source: String): (JSONValue | JSONParseError)`. Returns errors as data, no exceptions.
- **JSONTokenParser** (`json_token_parser.pony`, 589 lines) — streaming, incremental JSON token parser. Feed bytes with `feed()`, tokens are pushed to a `JSONTokenNotify` callback. Builds no tree — working memory is the container-depth stack and the partial string/number being scanned. Handles values split across chunk boundaries.
- **JSONPrinter** (`json_printer.pony`, 43 lines) — `primitive JSONPrinter` with `print(value): String iso^` and `pretty(value, indent)`.
- **JSONToken** (`json_token.pony`, 110 lines) — token types: `JSONTokenObjectStart`, `JSONTokenObjectEnd`, `JSONTokenArrayStart`, `JSONTokenArrayEnd`, `JSONTokenTrue`, `JSONTokenFalse`, `JSONTokenNull`, `JSONTokenKey`, `JSONTokenString`, `JSONTokenNumber`. Structural tokens and literals are primitives; data-carrying tokens are classes with a `value` field.
- **JSONReassembler** (`json_reassembler.pony`, 137 lines) — assembles token streams back into `JSONValue`s. Uses persistent collections internally.
- **JSONPath** — JSONPath query support for filtering/selecting from JSON structures.

### cli

**Location:** `packages/cli/` (cli.pony, command.pony, command_parser.pony, etc.)

Enhanced POSIX+GNU command line parsing with hierarchical commands.

- **CommandSpec** — defines a command with its name, description, options, and arguments.
- **Command** (`command.pony`, 193 lines) — parsed command with effective options and arguments. `class box Command` with `Option` and `Arg` inner classes. Each option/arg has a spec and a parsed value.
- **CommandParser** (`command_parser.pony`, 415 lines) — parses command-line arguments against a `CommandSpec`. Returns `(Command | CommandHelp | SyntaxError)`. Handles long options (`--option`), short option sets (`-abc`), positional arguments, and environment variables.
- **OptionSpec** / **ArgSpec** — define option/argument names, types, defaults, and descriptions.

### encode/base64

**Location:** `packages/encode/base64/` (base64.pony, 230 lines)

- **Base64** primitive — `encode_pem(data)`, `encode_mime(data)`, `encode_url(data)`, `encode(data)`, `decode_url(data)`, `decode(data)`. Supports PEM, MIME, and URL-safe base64 encodings.

### crypto

**Location:** `packages/crypto/` (multiple files)

Cryptographic primitives built on OpenSSL's libcrypto.

- **Digest** (`digest.pony`, 252 lines) — incremental hash computation. Constructors: `md5()`, `ripemd160()`, `sha1()`, `sha224()`, `sha256()`, `sha384()`, `sha512()`, `shake128(size)`, `shake256(size)`. Methods: `append(input)`, `final(): Array[U8] val`, `digest_size()`.
- **HmacSha256** (`hmac_sha256.pony`, 56 lines) — `apply(key, data): Array[U8] val ?` — HMAC-SHA256 per RFC 2104.
- **RandBytes** (`rand_bytes.pony`, 31 lines) — `apply(size): Array[U8] val ?` — cryptographically secure random bytes via OpenSSL's CSPRNG.
- **ConstantTimeCompare** (`constant_time_compare.pony`, 24 lines) — `apply(xs, ys): Bool` — time-independent comparison using `@CRYPTO_memcmp`.

### itertools

**Location:** `packages/itertools/` (iter.pony, 1176 lines)

- **Iter[A]** class — wraps iterators with a rich set of methods inspired by Python's itertools, Rust's Iterator, and Elixir's Enum/Stream.
- **Lazy methods** (return new Iter): `map`, `filter`, `filter_map`, `flat_map`, `take`, `skip`, `take_while`, `skip_while`, `step_by`, `cycle`, `dedup`, `unique`, `enum`, `interleave`, `interleave_shortest`, `intersperse`, `zip`, `zip2`, `zip3`, `zip4`, `chain`, `repeat_value`.
- **Eager methods** (consume the iterator): `collect`, `fold`, `fold_partial`, `count`, `all`, `any`, `find`, `last`, `nth`, `run`.
- **Stateful variants**: `map_stateful`, `filter_stateful`, `filter_map_stateful` — allow partial functions that can error.

### promises

**Location:** `packages/promises/` (promise.pony, 426 lines)

- **Promise[A]** actor — `be apply(value: A)` fulfills, `be reject()` rejects. `fun tag next[B](f)` chains a callback. `fun tag flatten_next[B](f)` chains with promise flattening.
- **Promise combinators**: `add` (combine two promises into a tuple), `join` (combine iterator of promises into array), `select` (first to complete), `timeout` (reject after expiration).
- **Promises[A]** primitive — static helpers for `join`.

### constrained_types

**Location:** `packages/constrained_types/` (constrained_types.pony, 182 lines; validator.pony, 74 lines)

- **Validator[T]** interface — `fun apply(i: T): ValidationResult`.
- **ValidationResult** — `(ValidationSuccess | ValidationFailure)`.
- **Constrained[T, F]** class — wraps a value of type T validated by validator F. `fun val apply(): T val` extracts the value.
- **MakeConstrained[T, F]** primitive — `fun apply(value: T): (Constrained[T, F] | ValidationFailure)`.

This package enables domain-driven design in the type system: you can create a type that can only be constructed through validation, making illegal states unrepresentable.

### debug

**Location:** `packages/debug/` (debug.pony, 82 lines)

- **Debug** primitive — `out(msg)`, `err(msg)` — output that only appears when compiled with `-d` flag. Uses `@fprintf` to stdout/stderr.
- **DebugOut** / **DebugErr** — stream selection primitives.

### term

**Location:** `packages/term/` (term.pony, 17 lines; ansi_term.pony, 523 lines)

- **ANSITerm** actor — builds text-based user interfaces in ANSI terminals. Handles raw mode (opt-in via `TerminalAuth`), escape sequence parsing (CSI, SS3, modifier keys), terminal resize detection, suspend/resume (SIGCONT). Methods: `prompt(value)`, `size()`, `dispose()`.
- **TerminalMode** — `set_raw()` / `restore()` for raw mode without ANSITerm.

### signals

**Location:** `packages/signals/` (signal_handler.pony, 110 lines)

- **SignalHandler** actor — listens for a specific signal. Up to 16 handlers per signal number. Uses ASIO event with `signal()` flag. Methods: `raise(auth)`, `dispose(auth)`.
- **SignalNotify** trait — `fun ref apply(times: U32): Bool` — called when the signal is received.

### format

**Location:** `packages/format/` (format.pony, 147 lines)

- **Format** primitive — string formatting with width, padding, alignment, and number format control (decimal, octal, hexadecimal). `apply(desc where width = ...)`, `int[A](v where width, align, fmt)`, `float[A](v where width, align, fmt)`.

### random

**Location:** `packages/random/` (random.pony, 226 lines)

- **Random** trait — `fun ref next(): U64` is the only required method. Provides default conversions to all integer/float types.
- **XorOshiro128Plus** — the default generator (type alias `Rand`). 128-bit state, seeded with two U64s.
- Methods: `u8()`, `u16()`, `u32()`, `u64()`, `u128()`, `int[N](n)`, `int_unbiased[N](n)`, `real(): F64`, `shuffle(array)`.

### uri

**Location:** `packages/uri/` (uri.pony, 292 lines)

- **URI** class — `class val URI is (Stringable & Equatable[URI])` — parsed URI-reference per RFC 3986. Fields: `scheme`, `authority`, `path`, `query`, `fragment`. Methods: `string()`, `query_params()`, `eq()`.
- **ParseURI** primitive — parses a URI string, returning `(URI | URIParseError)`.
- **ResolveURI** primitive — resolves a relative reference against a base URI per RFC 3986 section 5.

### strings

**Location:** `packages/strings/` (strings.pony, 6 lines)

Minimal package — just a docstring. The actual string utilities are in `builtin/string.pony`.

### capsicum

**Location:** `packages/capsicum/` (capsicum.pony, 7 lines)

Placeholder package for Capsicum capabilities on UNIX systems (primarily BSD). Currently just a docstring.

### stdlib

**Location:** `packages/stdlib/` (stdlib.pony, 12 lines)

The test runner package. Compiles and runs all stdlib tests.

---

## Patterns to Follow

### 1. Capability-Based Authority Hierarchy

The stdlib uses a strict authority hierarchy starting from `AmbientAuth`:

```
AmbientAuth → NetAuth → TCPAuth → TCPListenAuth / TCPConnectAuth → TCPServerAuth
AmbientAuth → NetAuth → DNSAuth
AmbientAuth → NetAuth → UDPAuth
```

Each authority is a primitive with a constructor that takes the parent authority. This enforces the principle of least authority at the type level. A web framework should follow this pattern: define authority primitives for each capability domain (file access, network access, process spawning, etc.) and require them in constructors.

**Key files:** `packages/builtin/ambient_auth.pony`, `packages/net/auth.pony`

### 2. Partial Functions with `?`

Pony's error handling is built into the type system. Methods that can fail are marked with `?`:

```pony
fun apply(i: USize): this->A ?    // raises if index out of bounds
fun find(s: String box): ISize ?  // raises if not found
fun parse(source: String): (JSONValue | JSONParseError)  // returns error as data
```

Callers must handle the error with `try/catch` or propagate it. The `?` is part of the type signature — you can't call a partial function without handling the error.

**Two patterns for errors:**
1. **Raise** — for exceptional conditions (index out of bounds, not found). Use `try/catch` or `?` propagation.
2. **Return as data** — for expected failure modes (parse errors, file not found). Use union types: `(Result | Error)`.

The JSON parser uses pattern 2: `parse()` returns `(JSONValue | JSONParseError)`. The process package uses pattern 2: `StartProcess` returns `(ProcessMonitor | ProcessError)`.

**Key files:** `packages/builtin/array.pony` (L131), `packages/json/json_parser.pony` (L20), `packages/process/process_monitor.pony` (L7)

### 3. The Notify Pattern

The stdlib uses a consistent notify pattern for asynchronous callbacks:

1. Define a trait with callback methods (e.g., `InputNotify`, `ProcessNotify`, `ServerTCPConnectionNotify`).
2. The actor or class holds a reference to the notify object.
3. When an event occurs, the actor calls the notify's methods.

**Example:** `InputStream` takes an `InputNotify` via `be apply(notify, chunk_size)`. When data arrives, it calls `notify.apply(data)`. When done, it calls `notify.dispose()`.

**Key files:** `packages/builtin/stdin.pony` (L7–17), `packages/process/process_monitor.pony` (L73–90), `packages/net/notifier/server_tcp_connection_notify.pony`

### 4. The State Machine Pattern

The net package's `TCPConnection` uses a state pattern with `_ConnectionState` subclasses. Each state encapsulates the behavior for that phase of the connection lifecycle (connecting, connected, SSL handshaking, shutting down, etc.).

The state is stored in a field: `var _state: _ConnectionState[TCP, Asio] ref`. Methods dispatch to the current state. State transitions are explicit via `_set_state()`.

This pattern is useful for any complex protocol implementation where the behavior depends on the connection phase.

**Key file:** `packages/net/tcp_connection.pony` (L17, L1785)

### 5. Backend Trait Abstraction

The net package abstracts the runtime's socket and ASIO operations behind traits (`TCPBackend`, `AsioBackend`). The production implementations (`RuntimeBackend`, `RuntimeAsio`) delegate to FFI calls. Test code can substitute fakes.

This pattern enables testing without real I/O and allows alternative backends.

**Key files:** `packages/net/tcp_backend.pony`, `packages/net/asio_backend.pony`, `packages/net/runtime_backend.pony`, `packages/net/runtime_asio.pony`

### 6. Persistent Data Structures for Immutable Values

The JSON package uses persistent collections (`pc.Map`, `pc.Vec`) for its immutable JSON values. Each mutation returns a new structure with structural sharing — unchanged subtrees are shared with the original.

This pattern is ideal for any domain where immutable data is the norm (configuration, ASTs, document models).

**Key files:** `packages/collections/persistent/vec.pony`, `packages/json/json_object.pony`, `packages/json/json_array.pony`

### 7. Constrained Types for Domain Validation

The `constrained_types` package enables making illegal states unrepresentable. A `Constrained[T, F]` type can only be constructed through a `Validator[T]`:

```pony
type Username is Constrained[String, UsernameValidator]
type MakeUsername is MakeConstrained[String, UsernameValidator]
```

The `MaxSpawn` type in the net package uses this pattern:
```pony
type MaxSpawn is Constrained[U32, MaxSpawnValidator]
```

**Key files:** `packages/constrained_types/validator.pony`, `packages/net/max_spawn.pony`

### 8. FFI Declarations as the Runtime Bridge

Every package that interacts with the OS or runtime uses `use @name[ReturnType](args)` declarations. These are the bridge between Pony's type-safe world and the C runtime. The builtin package has the most (memory allocation, hashing, OS setup), but every package that does I/O has its own FFI declarations.

The pattern is consistent:
1. Declare the C function signature with `use @name[ReturnType](args)`.
2. Call it like a Pony function: `@name(args)`.
3. Use `Pointer[T]` for C pointers, `NullablePointer[T]` for optional C pointers.

**Key files:** `packages/builtin/builtin.pony`, `packages/builtin/string.pony`, `packages/net/runtime_backend.pony`, `packages/files/file.pony`

### 9. Iterator Protocol

Every collection implements the `Iterator[A]` protocol: `has_next(): Bool` and `next(): A ?`. The `for` loop desugars to this protocol. The `Iter` class in itertools wraps any iterator and adds lazy/eager methods.

The pattern for implementing an iterator:
```pony
class MyIterator is Iterator[USize]
  var _cur: USize = 0
  var _has_next: Bool = true

  fun ref has_next(): Bool => _has_next

  fun ref next(): USize ? =>
    if not _has_next then error end
    _cur = _cur + 1
    if _cur >= limit then _has_next = false end
    _cur - 1
```

**Key files:** `packages/builtin/iterator.pony`, `packages/itertools/iter.pony`

### 10. Authority-Checked Constructors

Resources require authority in their constructors. You can't create a `TCPListener` without a `TCPListenAuth`, can't create a `File` without a `FilePath` (which itself requires authority), can't start a process without `ProcessAuth`.

This pattern ensures that authority flows through the system in a controlled way. A web framework should require appropriate authority tokens for every resource-creating constructor.

**Key files:** `packages/net/tcp_listener.pony` (L24), `packages/files/file.pony` (L137), `packages/process/process_monitor.pony` (L30)

---

## Open Questions

1. **How does the compiler's type checker enforce capability flow?** The stdlib declares authorities as primitives, but the actual enforcement (preventing unauthorized capability creation) happens in the compiler. The `ambient_auth.pony` docstring says "Ambient access to the root capability is denied outside of the builtin package" — this is a compiler rule, not a runtime check.

2. **What is the exact memory layout of Pony objects?** The `Pointer[A]` type gives raw access, but the layout of class/actor/primitive objects (header size, field alignment, GC metadata) is defined in the runtime (libponyrt), not in the stdlib. The `NetAddress` class has a docstring noting its fields must match `sockaddr_in6` exactly — this is one of the few places where the stdlib documents memory layout requirements.

3. **How does the scheduler interact with the notify pattern?** The stdlib shows the API (behaviors, notifies, ASIO events), but the actual scheduling (how behaviors are queued, how actors are pinned to threads, how the work-stealing scheduler operates) is in the runtime. The `RuntimeOptions` struct (`packages/builtin/runtime_options.pony`) exposes scheduler tuning parameters, but the implementation is in C.

4. **What are the performance characteristics of Robin Hood hashing vs. other approaches?** The `HashMap` uses Robin Hood linear probing. The stdlib doesn't include benchmarks, but the `collections/persistent/benchmarks/` directory exists for the persistent collections.

5. **How does the `use` directive resolution work exactly?** The docstring says it resolves to packages in `packages/`, but the exact resolution algorithm (how `use "collections/persistent"` maps to `packages/collections/persistent/`) and how library paths work with `use "lib:crypt32"` is partially in the compiler and partially in the build system.

6. **What is the full list of FFI symbols the runtime exports?** The stdlib uses dozens of `@pony_*` and `@ponyint_*` symbols, plus standard C library functions. The complete list is in the runtime's header files, not in the stdlib.

7. **How does the persistent Vec's HAMT actually work internally?** The `vec.pony` file shows the API and the `_VecNode` type, but the bit manipulation for the HAMT is in `_bits.pony` and `_vec_node.pony`, which are private implementation details.