# The ponyc Compiler — Deep Dive

## Overview

ponyc is a pass-based compiler written in C (with some C++ for linking). It compiles Pony source code into native binaries via LLVM. The compiler is organized around a pipeline of **passes** that progressively transform an AST from source text through type checking, optimization analysis, and finally LLVM IR generation.

The entry point is `src/ponyc-compiler/main.c`, which calls `compile_module()` for each input path. That function loads the program AST via `program_load()`, then calls `generate_passes()` which runs the codegen pipeline. The core logic lives in `src/libponyc/`.

The compilation flow is:

1. **Parse** source files into ASTs (per-file passes)
2. **AST passes** — sugar, scope, import, name resolution, flatten, traits, refer, expr, completeness, verify, finalisers
3. **Reachability analysis** — determine which types and methods are reachable
4. **Paint** — assign vtable indices
5. **Code generation** — LLVM IR generation per Pony module, then linking

The pass pipeline is defined in `src/libponyc/pass/pass.h` (lines 247–268) as an enum:

```
PASS_PARSE, PASS_SYNTAX, PASS_SUGAR, PASS_SCOPE, PASS_IMPORT,
PASS_NAME_RESOLUTION, PASS_TYPEALIAS_RECURSION, PASS_FLATTEN,
PASS_TRAITS, PASS_REFER, PASS_EXPR, PASS_COMPLETENESS, PASS_VERIFY,
PASS_FINALISER, PASS_C, PASS_REACH, PASS_PAINT, PASS_LLVM_IR,
PASS_BITCODE, PASS_ALL
```

Each AST node records which pass has been applied via a bitmask in the lower 5 bits (`AST_FLAG_PASS_MASK = 0x1F`, `ast.h:29`). The `ast_visit()` function in `pass.c:576` checks this and skips nodes that have already been through a given pass.

Passes are grouped into three categories (documented in `pass.h:14-43`):

- **File passes** (PARSE, SYNTAX): run once per source file when loaded
- **AST passes** (SUGAR through FINALISER): run on the whole program AST; new sub-ASTs created by a pass are "caught up" by running subsequent passes on them
- **Generate passes** (REACH, PAINT, LLVM_IR): run once on the complete program AST

The "catching up" mechanism is critical. When a pass creates a new sub-AST (e.g. the sugar pass expands a `for` loop into a `while` loop with hidden locals), the new nodes haven't been through earlier passes. `ast_passes_type()` and `ast_passes_subtree()` run the missing passes on the new subtree. This can happen recursively — a new anonymous class created during the expr pass gets caught up to the expr pass, and if its sugar pass creates another anonymous class, that one gets caught up too (`pass.h:35-38`).

## The Pass Pipeline

### Pass Manager (`src/libponyc/pass/pass.c`)

The main orchestration is in `ast_passes_program()` (line 498), which calls `ast_passes()` (line 465), which calls `ast_passes_run()` (line 322). This function runs passes in sequence using the `visit_pass()` helper (line 265), which checks pass limits and invokes `ast_visit()`.

The sequence in `ast_passes_run()`:

1. **SUGAR** — `pass_sugar` / `pass_sugar_post` (line 332)
2. **SCOPE** — `pass_scope` (line 342)
3. **IMPORT** — `pass_import` (line 348)
4. **NAME_RESOLUTION** — `pre_pass_names` / `pass_names` (line 354)
5. **TYPEALIAS_RECURSION** — `pass_typealias_recursion` (line 361)
6. **FLATTEN** — `pass_flatten` (line 368)
7. **TRAITS** — `pass_traits` (line 374)
8. **REFER** — `pass_pre_refer` / `pass_refer` (line 380)
9. **EXPR** — `pass_pre_expr` / `pass_expr` (line 390)
10. **attach_provided_bodies** — attaches checked trait method bodies to types (line 409)
11. **COMPLETENESS** — `pass_completeness` (line 417)
12. **VERIFY** — `pass_pre_verify` / `pass_verify` (line 424)
13. **FINALISER** — `pass_finalisers` (line 439)

After all AST passes, `ast_passes_program()` also runs:
- `genexport_header()` (line 505) — generates C export headers
- `gencshim()` (line 516) — compiles C shim sources with embedded clang

The `generate_passes()` function (line 555) runs the codegen pipeline via `codegen()`.

### Pass Options (`pass_opt_t`)

`pass_opt_t` (`pass.h:303-410`) carries all compiler state: the pass limit, verbosity, target triple, module search paths, safe modules, typecheck frame, error collection, interned string table, timing context, and mutation/coverage state. It's initialized in `pass_opt_init()` (line 102) and cleaned up in `pass_opt_done()` (line 119).

## Parsing

### Parser (`src/libponyc/ast/parser.c`, `parser.h`)

The parser is a **recursive descent parser with parser-grammar macros** defined in `parserapi.h`. The grammar rules are written using macros like `DEF()`, `RULE()`, `TOKEN()`, `SKIP()`, `SEQ()`, `WHILE()`, `OPT()`, `IF()`, `IFELSE()`, `RESTART()`, `SCOPE()`, `ANNOTATE()`, `AST_NODE()`, `TOKEN()`, `MAP_ID()`, `SET_FLAG()`, `TERMINATE()`.

The entry point is `pass_parse()` (parser.c:1386), which calls `parse()` from `parserapi.c` with the `file` rule.

Key grammar rules:

- **`file`** (line 1371): `{use} {class}` — a file contains use commands and type definitions, terminated by EOF
- **`class_def`** (line 1281): `TYPE | INTERFACE | TRAIT | PRIMITIVE | STRUCT | CLASS | ACTOR` followed by annotations, capability, name, type params, provides clause, docstring, and members
- **`method`** (line 1240): `FUN | BE | NEW` with annotations, capability, name, type params, params, return type, iftype guard, error flag, body
- **`field`** (line 1261): `VAR | LET | EMBED` with name, type, optional value
- **`rawseq`** (line 1173): sequence of statements — parsed **iteratively** (not right-recursively) to keep parser stack depth independent of statement count (issue #3660, noted at line 1168)

The parser deliberately allows some illegal syntax for better error reporting — the **syntax pass** (line 309 in `pass.c`) catches these afterward.

Notable design choice: **no operator precedence** for infix operators (parser.c:37-42). All infix operators have the same precedence; parentheses are required to disambiguate. This is checked in the syntax pass.

The parser produces AST nodes with token IDs from `ast/token.h`. Key token types include:
- `TK_ID`, `TK_INT`, `TK_FLOAT`, `TK_STRING`, `TK_TRUE`, `TK_FALSE`
- `TK_VAR`, `TK_LET`, `TK_EMBED` (fields)
- `TK_FUN`, `TK_BE`, `TK_NEW` (methods)
- `TK_CLASS`, `TK_ACTOR`, `TK_PRIMITIVE`, `TK_STRUCT`, `TK_TRAIT`, `TK_INTERFACE`, `TK_TYPE`
- `TK_ISO`, `TK_TRN`, `TK_REF`, `TK_VAL`, `TK_BOX`, `TK_TAG` (capabilities)
- `TK_NOMINAL`, `TK_UNIONTYPE`, `TK_ISECTTYPE`, `TK_ARROW` (types)
- `TK_SEQ`, `TK_IF`, `TK_WHILE`, `TK_REPEAT`, `TK_FOR`, `TK_MATCH`, `TK_TRY`, `TK_RECOVER`, `TK_CONSUME`

### AST Structure (`src/libponyc/ast/ast.h`, `ast.c`)

The AST is a tree of `ast_t` nodes. Each node has:
- A `token_id` (the node type, e.g. `TK_FUN`, `TK_SEQ`)
- Children (linked list via `ast_child`/`ast_sibling`)
- A source position (line, column, length)
- A source reference (for error reporting)
- A symbol table (optional, for scoping)
- Flags (32-bit bitmask for pass tracking, error/send status, etc.)
- Opaque `ast_data` pointer (used to attach compiler-generated data like `module_t*`, `reach_type_t*`)

The AST is built by the parser and progressively mutated by passes. Key mutations:
- Sugar pass rewrites `for` loops into `while` loops, adds default capabilities, adds `runtime_override_defaults` methods
- Scope pass populates symbol tables
- Refer pass resolves `TK_REFERENCE` nodes to their definitions
- Expr pass resolves types, performs type checking

## Analysis / Type Checking

### The Type System

Pony's type system is built on **reference capabilities** — six capabilities that control how references can be used:

| Capability | Meaning |
|-----------|---------|
| `iso` | Isolated — unique ownership, no other references |
| `trn` | Transition — temporary, can be consumed |
| `ref` | Mutable reference — can read and write through it |
| `val` | Immutable reference — can read but not write |
| `box` | Reader — can read but not write or consume |
| `tag` | Opaque — no operations allowed (can send messages) |

Plus **ephemerality** markers: `^` (ephemeral, temporary) and `!` (aliased).

Generic capabilities (`#read`, `#send`, `#share`, `#alias`, `#any`) are used for type parameter constraints.

### Capability System (`src/libponyc/type/cap.h`, `cap.c`)

The capability lattice is implemented with:

- **`is_cap_sub_cap()`** (cap.h:21): checks if every instantiation of `sub` is a subtype of every instantiation of `super`
- **`is_cap_sub_cap_constraint()`** (cap.h:28): for type parameter constraints — every instantiation of sub is a member of the set of super
- **`is_cap_compat_cap()`** (cap.h:55): symmetric compatibility check for intersection types
- **`cap_glb()`** / **`cap_lub()`** (cap.h:117-123): greatest lower bound and least upper bound in the capability lattice
- **`cap_series_replay()`** (cap.h:189): replays recorded capability changes from a starting capability

Capabilities are tracked as a **series of changes** (`capentry_kind_t`, cap.h:71-86):
- `CAPENTRY_CONSUME`, `CAPENTRY_RECOVER`, `CAPENTRY_CHAIN`, `CAPENTRY_ALIAS`, etc.
- Each change is recorded with its kind, operands, and source position
- The series is replayed to determine the final capability

Ephemerality operations (`cap_eph_op_t`, cap.h:91-98): `CAP_EPH_ALIAS`, `CAP_EPH_CONSUME`, `CAP_EPH_UNALIAS`, `CAP_EPH_STRIP`.

Key functions:
- `type_cap()` (cap.h:156): gets the current capability of a type after all recorded changes
- `type_convert()` (cap.h:362): records a capability change
- `type_view()` (cap.h:384): records a viewpoint adaptation
- `type_normalize_caps()` (cap.h:164): replaces recorded changes with the final capability (called after type checking is complete)

### Subtyping (`src/libponyc/type/subtype.h`, `subtype.c`)

`is_subtype()` (subtype.h:15) checks whether `sub` is a subtype of `super`, with an error frame for diagnostics.

Key subtyping rules:
- **Capability subtyping**: `iso <: ref`, `trn <: ref`, `ref <: val`, `val <: box`, `box <: tag`
- **Nominal subtyping**: a class is a subtype of its traits/interfaces and their parents
- **Union types**: `T <: (T | U)` and `(T | V) <: (T | U | V)`
- **Intersection types**: `(T & U) <: T` and `(T & U) <: U`
- **Tuple types**: structural — `(I32, F64) <: (I32, F64)`
- **Type parameters**: checked against their constraints

The recursion-divergence guard (`is_subtype_noting_guard`, subtype.h:26) handles the case where recursive type definitions could cause infinite loops (ponylang/ponyc#1216).

### Type Checking Pass (`src/libponyc/pass/expr.c`)

The expr pass is the core type-checking pass. It:
- Resolves types for all expressions
- Checks type safety (subtype relationships, capability compatibility)
- Performs type-dependent sugar replacements
- Resolves method calls and their return types
- Handles `try`/`else`/`then` blocks, `recover` blocks, `consume` expressions
- Checks that `this` has the right capability for the method

The `pass_expr()` function is called via `visit_pass()` in `ast_passes_run()`. It processes each AST node, resolving types bottom-up.

Key type-checking operations:
- `is_subtype()` — checks assignability
- `lookup()` / `lookup_try()` — resolves method/field names in the symbol table
- `deferred_reify()` — reifies generic types with actual type arguments
- `type_cap()` / `type_convert()` — tracks capability changes

### Scope Pass (`src/libponyc/pass/scope.c`)

The scope pass populates symbol tables for all scopes:
- Module-level type names
- Type-level field and method names
- Method-level parameter names
- Block-level local variable names

It also handles `use` commands, loading other modules. Aliased `use` commands are fully handled immediately; unaliased ones defer merging to the import pass.

The scope pass creates special scopes for:
- Sub-expression sequences that declare locals (`SUBEXPR_SCOPE_ANNOTATION`)
- Field initializers (`FIELD_INIT_ANNOTATION`)
- Lambda capture values (`CAPTURE_VALUE_ANNOTATION`)
- Type field initializers (`TYPE_FIELD_INIT_ANNOTATION`)

### Traits Pass (`src/libponyc/pass/traits.c`)

The traits pass adds methods inherited from traits and interfaces to each entity. It:
- Copies method signatures from traits/interfaces
- Marks inherited methods with `PROVIDED_ANNOTATION`
- Detects dependency loops (using the `data` field of AST nodes as markers)
- Handles ambiguous default bodies

After the expr pass, `attach_provided_bodies()` attaches the checked signature and body of each provided method to the type, with trait type arguments substituted.

### Refer Pass (`src/libponyc/pass/refer.c`)

The refer pass resolves all `TK_REFERENCE` nodes by finding definitions in the symbol table and converting them to appropriate node types (`TK_FVARREF`, `TK_FLETREF`, `TK_VARREF`, `TK_LETREF`, `TK_PARAMREF`, etc.).

It tracks symbol status (defined, consumed, undefined) across the AST to enforce:
- Variables must be defined before use
- Consumed variables cannot be used again
- Fields must be initialized

It sets `AST_FLAG_JUMPS_AWAY` and `AST_FLAG_INCOMPLETE` flags as appropriate.

### Verify Pass (`src/libponyc/pass/verify.c`)

The verify pass performs checks not required for type resolution:
- Checks that constructors on Main have the right signature
- Checks that runtime options are valid
- Checks primitive `_init` methods
- Checks `_final` methods
- Records `AST_FLAG_CAN_ERROR` and `AST_FLAG_CAN_SEND` flags

### Finaliser Pass (`src/libponyc/pass/finalisers.c`)

Checks that finalisers don't perform restricted operations (creating actors, sending messages).

## Code Generation

### Codegen Entry Point (`src/libponyc/codegen/codegen.c`)

The `codegen()` function (line 1245) is the entry point:

```c
bool codegen(ast_t* program, pass_opt_t* opt) {
    compile_t c;
    memset(&c, 0, sizeof(compile_t));
    init_module(&c, program, opt);
    init_runtime(&c);
    codegen_init_modules(&c, program);
    genprim_reachable_init(&c, program);
    bool ok = genexe(&c, program);
    codegen_cleanup(&c);
    return ok;
}
```

`init_module()` sets up the LLVM context, target machine, data layout, and IR builder. `init_runtime()` declares runtime function prototypes (`pony_ctx`, `pony_create`, `pony_alloc`, `pony_sendv`, etc.) and sets up LLVM types.

### Compile State (`compile_t`, `codegen.h:179-292`)

The `compile_t` struct holds all codegen state:
- LLVM context, module, builder, target machine, target data
- Runtime type references (`void_type`, `i1`, `i8`, ..., `ptr`, `object_type`, `msg_type`)
- Runtime function declarations
- Per-module state (each Pony module gets its own LLVM module)
- Current compile frame stack
- Reachability analysis results
- String interning table for generated names

### Type Layout (`src/libponyc/codegen/gentype.c`, `gentype.h`)

`gentypes()` generates LLVM type definitions for all reachable types. For each type:

- **Primitives** (I8, U8, I16, U16, I32, U32, I64, U64, I128, U128, F32, F64, Bool): mapped directly to LLVM integer/float types. `Bool` uses `i1` for value type but `i8` for memory type (except on PPC32 Darwin where it's `i32`).
- **Pointer / NullablePointer**: mapped to `c->ptr` (opaque `i8*`)
- **Interfaces / Traits**: `use_type` and `mem_type` are both `c->ptr` (object pointer)
- **Classes / Actors**: have a descriptor pointer, then fields. The descriptor contains the vtable, field descriptors, and type info.
- **Structs**: fields directly, no descriptor (stack-allocated)
- **Primitives with bare methods**: boxed (have a descriptor)
- **Tuples**: LLVM struct types with the tuple elements
- **Unions / Intersections**: just `c->ptr`

The `compile_type_t` struct (gentype.h:9-40) holds:
- `alloc_size`: size of the allocated object
- `structure` / `structure_ptr`: LLVM struct type for the object
- `primitive`: the LLVM primitive type (for primitives)
- `use_type`: type used for values
- `mem_type`: type used for memory (may differ from use_type for Bool)
- `desc_type` / `desc`: descriptor type and global value
- `trace_fn` / `final_fn` / `dispatch_fn`: runtime function pointers
- `di_type`: debug info type

### Method Generation (`src/libponyc/codegen/genfun.c`, `genfun.h`)

Methods are generated by `genfun_method_bodies()`. For each method:

1. **`make_signature()`** (genfun.c:89): builds the LLVM function type. Parameters include the receiver (unless bare) and all method parameters. For partial methods (those that can raise errors), the return type is wrapped in `{T, i1}` (value + error flag).

2. **Behaviours (`TK_BE`)**: get both a **sender** function and a **handler** function. The sender allocates a message, copies arguments into it, and sends it via `pony_sendv`. The handler receives the message, destructures it, and calls the actual method.

3. **Actor constructors (`TK_NEW` on actors)**: also get sender/handler pairs.

4. **Bare methods (`@`)**: use C calling convention (`LLVMCCallConv`) and external linkage.

5. **Message type**: for behaviours, a message struct is created with `{i32 size, i32 id, ...params}`. The `id` field is the vtable index, used by the dispatch function to route the message.

### Behaviour Message Passing (`src/libponyc/codegen/gencall.c:1177`)

`gen_send_message()` generates the code for sending a message to an actor:

1. Allocate a message via `pony_alloc_msg(size, id)` where `id` is the vtable index
2. Copy arguments into the message struct fields
3. If any argument needs GC tracing, call `pony_gc_send` before copying, trace each argument, then `pony_send_done` after
4. Call `pony_sendv(ctx, actor, msg, msg, true)` to enqueue the message

For actor constructors, `pony_sendv_single` is used instead.

### Dispatch Function (`genfun.c:488`)

Each actor type gets a `dispatch_fn` that routes incoming messages to the right handler. It's a switch on the message ID (vtable index). Each case destructures the message, loads arguments from message fields, traces them if needed (`pony_gc_recv`), and calls the handler function.

### Main Function (`src/libponyc/codegen/genexe.cc:133`)

`gen_main()` generates the C `main` function:

1. Call `pony_init(argc, argv)` to initialize the Pony runtime
2. Get the runtime context via `pony_ctx()`
3. Create the Main actor via `pony_create(ctx, descriptor, false)`
4. Become the Main actor via `ponyint_become(ctx, actor)`
5. Create an `Env` object on the Main actor's heap
6. Run primitive initialisers
7. Send the `_start` message to Main
8. Call `pony_start()` to run the runtime event loop
9. Return `pony_get_exitcode()`

### Expression Code Generation (`src/libponyc/codegen/genexpr.c`)

`gen_expr()` is the main dispatch for generating LLVM IR from AST expressions. It handles:
- `TK_SEQ` — sequences
- `TK_FVARREF` / `TK_FLETREF` — field loads
- `TK_VARREF` / `TK_LETREF` — local variable loads
- `TK_CALL` — method calls (via `gen_call()`)
- `TK_IF` — conditionals
- `TK_WHILE` / `TK_REPEAT` — loops
- `TK_MATCH` — pattern matching
- `TK_TRY` — error handling
- `TK_RECOVER` — capability recovery
- `TK_ARRAY` — array literals
- `TK_TUPLE` — tuple construction
- `TK_LAMBDA` — lambda expressions
- And many more

### Reachability Analysis (`src/libponyc/reach/reach.h`, `reach.c`)

The reach pass determines which types and methods are reachable from the program's entry points (Main's `create` method and `Env`'s `_create`). It:

- Starts from the entry points and traverses all called methods
- Builds a set of reachable types and methods
- Resolves generic type instantiations
- Tracks the subtype relationships needed for dispatch

The `reach_t` struct holds:
- `types`: hashmap of all reachable types
- `concretes`: cache of concrete nominal types (PRIMITIVE, CLASS, ACTOR, TUPLETYPE)
- `traits`: cache of abstract types (TRAIT, INTERFACE, UNIONTYPE, ISECTTYPE)
- Counters for object, numeric, tuple, and trait type counts

After reach, `reach_finish()` adds subtype relations that reach couldn't prove directly.

### Paint (`src/libponyc/reach/paint.h`)

`paint()` performs colour allocation for vtable index assignment. Each method in a concrete type gets a unique vtable index. The paint algorithm ensures that subtypes share vtable slots with their supertypes where possible, enabling efficient dynamic dispatch.

### C Shims (`src/libponyc/codegen/gencshim.h`, `gencshim.cc`)

C shim sources (`.c` files next to `.pony` files) are compiled with an embedded clang. The `gencshim()` function runs during `ast_passes_program()` (before codegen). It:
- Collects `.c` files from each module directory
- Compiles them with clang, using the target triple and features
- Records the resulting object paths on the program for the linker

### Runtime Attributes (`codegen.c:169-431`)

`codegen_set_runtime_attrs()` adds LLVM attributes to runtime function declarations that clang can't infer from C source. For example:
- `pony_ctx`: `nounwind`, `memory(none)` (reads thread-local, but it doesn't change between thread start and unregister)
- `pony_create`: `nounwind`, `noalias`, `dereferenceable(actor_pad + ptr_size)`, `align(POOL_MIN)`
- `pony_alloc`: `nounwind`, `noalias`, `dereferenceable_or_null(HEAP_MIN)`, `align(HEAP_MIN)`
- `pony_sendv`: `nounwind`

These attributes are critical for LLVM optimization — without them, LLVM can't safely inline or optimize calls to runtime functions.

## The Builtin Package

### Structure (`packages/builtin/`)

The builtin package contains types the compiler needs to know exist and types with "magic" internal workings. Key files:

- `builtin.pony`: the package declaration and FFI imports from the runtime (`pony_ctx`, `pony_alloc`, `pony_exitcode`, etc.)
- `none.pony`: the `None` type — the bottom type, no values
- `bool.pony`: `Bool` type
- Numeric types: `I8`, `I16`, `I32`, `I64`, `I128`, `U8`, `U16`, `U32`, `U64`, `U128`, `F32`, `F64`
- `array.pony`: `Array[T]` — growable array
- `string.pony`: `String` — string type
- `platform.pony`: `Platform` — platform information
- `env.pony`: `Env` — environment (argc, argv, envp)
- `pointer.pony`: `Pointer[T]` — typed pointer
- `seq.pony`: `Seq[T]` — sequence trait
- `iterator.pony`: `Iterator[T]` — iterator trait

### How Primitives Work

Primitives in Pony are value types. The compiler special-cases them in several places:

1. **Type layout** (`gentype.c:52-198`): numeric primitives get LLVM primitive types directly (i8, i16, i32, i64, i128, f32, f64). `Bool` gets `i1` for values but `i8` for memory.

2. **Arithmetic operations**: handled in `genoperator.c` — the compiler generates LLVM arithmetic instructions directly for primitive operations.

3. **Comparison**: `genprim.c` generates comparison functions for primitives.

4. **FFI**: `builtin.pony` imports runtime functions via `use @pony_ctx[Pointer[None]]()` syntax. The `@` prefix marks FFI declarations.

5. **`genprim_builtins()`** (`genprim.h:20`): generates compiler-supplied implementations for builtin methods that don't have Pony source (like `Array` trace functions, `Platform` methods, `Pointer` methods).

6. **`genprim_reachable_init()`** (`genprim.h:22`): initializes the reachability analysis for builtin types that need special handling.

### Special-Cased Types

The compiler special-cases these builtin types in `gentype.c`:
- All numeric types (I8–U128, F32, F64) — mapped to LLVM primitive types
- `Bool` — special memory representation
- `Pointer` / `NullablePointer` — mapped to opaque pointers
- `Array` — gets compiler-generated trace functions
- `String` — gets compiler-generated trace functions
- `Platform` — gets compiler-generated methods

## Errors and Diagnostics

### Error System (`src/libponyc/ast/error.h`, `error.c`)

Errors are collected in an `errors_t` struct (error.c:37-48) which is a linked list of `errormsg_t` nodes. Each error has:
- `file`: source file path
- `line`, `pos`: position in the source
- `msg`: error message
- `source`: the source line (for context)
- `frame`: linked list of continuation/error chain entries
- `next`: next error in the collection

Key functions:
- `error()` / `errorv()`: emit a new error with location and printf-style message
- `error_continue()` / `errorv_continue()`: add continuation info to the latest error
- `ast_error()` / `ast_error_continue()`: same but using AST node positions
- `errorframe()` / `errorframe_report()`: build error frames for complex diagnostics
- `errorf()` / `errorf_at()`: emit errors with just a filename (no source_t)

Errors can be printed immediately or collected and printed later via `errors_print()`. The `errors_set_immediate()` function controls this.

Error printing (error.c:113-150) shows:
```
file:line:pos: error message
    source line with caret
```

The caret points to the error position, with tabs preserved for alignment.

### Error Frames

Error frames (`errorframe_t`) allow building complex diagnostics with multiple locations. They're used for:
- Subtype mismatch errors (showing both types)
- Method resolution errors (showing the method and the expected signature)
- Provided method errors (noting which trait provided the method)

The `PROVIDED_NOTE_START` / `PROVIDED_NOTE_INHERITED` macros (error.h:153-154) define the note format for errors in inherited methods.

## Open Questions

1. **How does the compiler handle circular module dependencies?** The module dependency graph uses strongly connected components (SCCs) via `module_dependency_groups()` in `package.c:1683`. Modules in the same SCC are grouped together. The import pass handles merging symbols from unaliased `use` commands, which is deferred from the scope pass to handle circular dependencies.

2. **How does viewpoint adaptation work in codegen?** The `type_view()` function records viewpoint changes, and `cap_series_replay()` replays them. But how this translates to LLVM IR for method calls with viewpoint-adapted receivers isn't fully clear from the code read.

3. **How does the GC interaction work for message passing?** The `pony_gc_send` / `pony_send_done` / `pony_gc_recv` calls in message passing suggest a write-barrier-like mechanism, but the exact protocol (especially for self-sends and round-trip objects) isn't fully documented in the compiler source.

4. **How does the `flatten` pass interact with deferred viewpoint types?** The `flatten_check_deferred_types()` mechanism (flatten.h:21) suggests that some viewpoint constraints are checked after the flatten pass removes them from the tree. The interaction between nested pass runs and this deferral is complex.

5. **What is the exact algorithm for vtable index assignment in `paint()`?** The paint.h header says it does "colour allocation for vtable index assignment" but the algorithm details are in paint.c, which wasn't read in detail.