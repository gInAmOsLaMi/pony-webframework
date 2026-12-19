# Pony Tools Deep Dive

This document covers the internal architecture of the Pony toolchain: ponyc (the compiler driver and compiler), ponylink (the linker), pony-lint, pony-doc, pony-lsp, and corral (the package manager). All findings are drawn from the actual source in the `ponyc` and `corral` repositories.

---

## Overview

The Pony toolchain is split into several cooperating programs. The key architectural insight is that **ponyc is not one program — it is two**. The user-facing `ponyc` binary is a thin POSIX driver that spawns `ponyc-compiler` as a child process, waits for compilation to finish, then runs `ponylink` separately. This separation exists so the compiler's memory (LLVM IR, AST, symbol tables) is fully released before the linker starts, avoiding memory bloat during the link phase.

The tools share a common library, `pony_compiler` (in `tools/lib/ponylang/pony_compiler/`), which wraps libponyc's C API in Pony. This library provides `Compiler.compile()` and `CompileSession` — resumable compilation sessions that let tools stop compilation at a specific pass (e.g. `PassParse` for syntax-only inspection, `PassExpr` for type-aware analysis) and then resume to a higher pass if needed.

---

## ponyc — The Driver (`src/ponyc/main.cc`)

### What it is

`ponyc` is a C++ program that acts as a **process manager**, not a compiler. It does no parsing, no code generation, no linking itself. Its job is to:

1. Find `ponyc-compiler` in the same directory as itself (line 191: `compiler_path = std::string(dir) + PONY_COMPILER_NAME`).
2. Start `ponyc-compiler` as a child process, forwarding all command-line arguments and signals.
3. Wait for compilation to complete.
4. Run `ponylink` as a separate child process for the link step.

### The link handoff protocol (POSIX)

The most interesting part of the driver is the **link handoff** mechanism, described in `src/common/ponylink_job.h`.

When `ponyc` starts `ponyc-compiler`, it creates a pipe and passes the write end's file descriptor as the first argument: `--link-handoff=<fd>` (line 208: `std::string handoff = PONYC_LINK_HANDOFF_OPT + std::to_string(fds[1])`). The compiler collects this argument, removes it from `argv`, and uses the pipe to hand the link job back to the driver.

The protocol works as follows:

- The compiler runs all compilation passes for every package **except** the last package, which it defers.
- For the last package, instead of running `ponylink` itself, the compiler writes a job to the pipe: a sequence of NUL-terminated strings — ponylink's absolute path, then `--ponyc-job` (the `PONYLINK_JOB_FLAG`), then ponylink's arguments (starting with `--args <path>`), then `--end-of-job` (`PONYC_JOB_END`).
- The driver reads the pipe until the compiler closes its write end (i.e. exits). It parses the job with `split_job()` (line 123), which validates the format: ponylink's path must be absolute, `PONYLINK_JOB_FLAG` must be second, `PONYC_JOB_END` must be last.
- If compilation succeeded, the driver runs `ponylink` with the job's arguments (without `PONYC_JOB_END`).
- If compilation failed, the driver runs `ponylink --abandon` to remove temporary files without linking.
- If `ponylink` fails for any reason other than `PONYLINK_EXIT_USAGE`, the driver runs `ponylink --abandon` again as cleanup.

This design means the compiler's memory is fully freed before `ponylink` starts. The driver also ensures fds 0, 1, and 2 are open before creating the pipe (line 98–118: `open_standard_fds()`), so the pipe can't accidentally become a child's stdout.

### Signal handling

The driver uses `pony_forward_spawn()` to start children. This helper blocks the four forwarding signals (SIGINT, SIGQUIT, SIGTERM, SIGHUP) in the child until the child has set them to `SIG_IGN`, preventing a race where a signal kills the child before it can ignore it. The driver then waits for the child and re-raises the signal on itself if it was forwarded (line 77–94: `finish()`).

### Windows behavior

On Windows, the driver is even simpler: it creates a Windows Job Object with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` (line 437), starts `ponyc-compiler` suspended, assigns it to the job, then resumes it. The compiler links everything itself on Windows; the driver just waits and passes through the exit code.

---

## ponyc-compiler — The Actual Compiler (`src/ponyc-compiler/main.c`)

### What it is

`ponyc-compiler` is the real compiler. It is a C program that links against libponyc (the C library that powers all Pony compilation). It handles:

- Command-line argument parsing via `ponyc_opt_process()` (from `src/libponyc/options/options.c`)
- Option processing: `--release`/`--debug`, `--output`, `--path`, `--define`, `--triple`, `--cpu`, `--features`, `--pass`, `--verbose`, `--ast`, `--stats`, `--pass-timings`, `--static`, `--pic`/`--nopic`, `--lib-path`, `--plugin`, `--mutate`, and many more (full list in `options.c` lines 77–126)
- Module loading and parsing via `program_load()` (from `src/libponyc/ast/parserapi.h`)
- Running all compilation passes via `generate_passes()` (from `src/libponyc/pass/pass.h`)
- LLVM IR generation and linking

### How it differs from the ponyc driver

The driver (`ponyc`) does zero compilation work. It only manages process lifecycle. The compiler (`ponyc-compiler`) does all the actual work: parsing, type checking, code generation, and (on Windows or when not deferring) linking.

The key difference in responsibility:

| | ponyc (driver) | ponyc-compiler |
|---|---|---|
| Language | C++ | C |
| Role | Process manager | Compiler |
| Parses args | No (passes through) | Yes (`ponyc_opt_process`) |
| Links | Runs ponylink as child | Generates IR, writes args file, runs ponylink itself (or hands off) |
| Memory | Minimal | Holds all LLVM IR, AST, symbol tables |

### The link handoff from the compiler side

When `ponyc-compiler` receives `--link-handoff=<fd>`, it sets `opt.defer_link = true` for the last package only (line 269: `opt.defer_link = (handoff_fd != -1) && ok && (i == (argc - 1))`). After all packages compile, it calls `ponyc_take_pending_link()` to get the deferred link job, then `ponyc_write_link_job()` to write it to the pipe. If compilation failed, it calls `ponyc_abandon_link()` to clean up instead.

On Linux and FreeBSD, the compiler also calls `die_with_parent()` (line 101) using `prctl(PR_SET_PDEATHSIG, SIGKILL)` so it exits immediately if the driver is killed, rather than running to completion and finding the pipe closed.

### Command-line option processing

Options are defined as a static array in `src/libponyc/options/options.c` (lines 77–126). The `ponyc_opt_process()` function (line 392) loops over `ponyint_opt_next()` calls, dispatching each option to set fields on `pass_opt_t`. Notable options include:

- `--define`/`-D`: defines build flags (conditional compilation)
- `--path`/`-p`: adds module search paths
- `--pass`/`-r`: limits compilation to a specific pass (for debugging)
- `--verbose`/`-V`: verbosity level 0–4
- `--triple`, `--cpu`, `--features`: target configuration
- `--mutate`, `--mutate-operators`, `--mutate-scope`: mutation testing instrumentation

The `--pass` option is particularly interesting: it lets you stop compilation at any pass in the pipeline (e.g. `PassParse`, `PassExpr`, `PassFinaliser`), which is exactly what the tools (pony-lint, pony-doc, pony-lsp) use via the `CompileSession` API.

---

## ponylink — The Linker (`src/ponylink/main.cc`)

### What it is

`ponylink` is a C++ program that wraps LLVM's LLD linker. It has two modes:

1. **`ponylink <args-file>`** — reads lld arguments from a file (one per line) and calls `lld::lldMain()`. This is the simple mode used when the compiler links directly.
2. **`ponylink --ponyc-job <options>`** — runs a link job prepared by the compiler, then does post-link work: report failures, remove temporary files, rebuild macOS dSYM bundles, and move mutation info into place.

### How it links

In its simple mode (line 291–327), `ponylink` reads the args file line by line, builds a `vector<const char*>`, and calls `lld::lldMain()` with the arguments. It dispatches to the appropriate lld backend (ELF, Mach-O, COFF, MinGW, Wasm) based on the target. The lld stderr output is captured into a string stream and printed to stderr after lld finishes.

In job mode (line 175–269), `ponylink` first parses its options (`--args`, `--remove`, `--remove-on-success`, `--remove-tree`, `--dsym`, `--mutate`, `--verbose`, `--abandon`), then spawns itself as a child process in simple mode to run the actual link. This gives lld a clean address space. After the link succeeds, it:

- Rebuilds the macOS dSYM bundle if `--dsym` was given (line 151–173: `rebuild_dsym()`)
- Renames the mutation info file from temp to final path (line 250–251)
- Removes temporary files and directories

If the link fails, it removes all temporary files and reports the error.

### Exit codes

- `0` — success
- `PONYLINK_EXIT_FAILED` (255) — link failed, ponylink printed why and cleaned up
- `PONYLINK_EXIT_USAGE` (1) — bad options, nothing removed
- `PONYLINK_EXIT_MUTATE_INFO` (4) — executable linked but mutation info couldn't be moved

The driver uses these codes to decide whether to run `--abandon` cleanup.

---

## The Shared Compiler Library: `pony_compiler` (`tools/lib/ponylang/pony_compiler/`)

### What it is

A Pony library that wraps libponyc's C API. It provides the interface that pony-lint, pony-doc, and pony-lsp all use to compile Pony code and inspect the AST.

### Key types

- **`Compiler`** (primitive in `compiler.pony`): the simple one-shot API. `Compiler.compile(path)` compiles a module and returns `Program val` or `Array[Error] val`. Discards all compilation state before returning.
- **`CompileSession`** (class in `compile_session.pony`): a resumable compilation session. Created with a target path and a `limit` pass (e.g. `PassParse`). Keeps the compilation state alive so `continue_to(limit)` can resume to a higher pass. This is what pony-lint uses to compile to `PassParse` first, then continue to `PassExpr` only if expr-level rules are needed.
- **`Program val`** / **`Module val`** / **`AST`**: wrappers around the C-level AST. `Program` owns the AST and frees it in `_final()`. `Module` gives access to the module's files and qualified name. `AST` nodes have `id()` (token type), `children()`, `parent()`, `source_file()`, `line()`, `definitions()`, etc.

### How tools use it

pony-lint creates a `CompileSession` with `limit = PassParse`, gets the `Program`, walks the AST with an `_ASTDispatcher` visitor, then calls `session.continue_to(PassExpr)` only if expr-level rules need type information. This avoids the cost of full type-checking for modules that only need syntax-level checks.

pony-doc compiles to `PassTraits` (enough for type information) and extracts documentation IR from the AST.

pony-lsp compiles to `PassFinaliser` (full compilation) in a background actor, caching the result for IDE features.

---

## pony-lint (`tools/pony-lint/`)

### What it is

A linter for Pony source code. It checks both textual style (whitespace, comment spacing, line length) and AST-level rules (naming conventions, exhaustive match, docstring presence).

### Architecture

The linter has a **two-phase pipeline** (documented in `linter.pony` lines 10–37):

1. **Text phase** (`run_text_phase`): discovers `.pony` files, loads their source, parses suppressions (`// pony-lint:ignore` comments), and runs enabled `TextRule`s. Each file's rules are resolved from directory-specific config via `ConfigResolver`.

2. **AST phase** (`run_ast_module`): groups files by directory (module), compiles each module via `CompileSession` at `PassParse`, runs parse-level AST rules, then optionally continues to `PassExpr` for rules that need type information.

The two phases are driven separately from actor behaviors (`_process_next_module` at line 250) so GC can collect each module's `Program val` (and its C-level AST) before the next compilation. Without this, repos with many modules would accumulate all ASTs in memory.

### Rule system

Rules are divided into two traits:

- **`TextRule`** (`text_rule.pony`): stateless primitives that examine a `SourceFile` line by line. Each has `id()`, `category()`, `description()`, `default_status()`, and `check(source)`. Registered rules include: `TrailingWhitespace`, `HardTabs`, `CommentSpacing`, `IndentationSize`.

- **`ASTRule`** (`ast_rule.pony`): stateless primitives that examine AST nodes. Each declares which token types it cares about via `node_filter()`, and which compilation pass it needs via `required_pass()` (defaults to `PassParse`). The dispatcher only calls `check()` for matching nodes. Registered rules include: `LineLength`, `TypeNaming`, `MemberNaming`, `FileNaming`, `ModuleNaming`, `PublicDocstring`, `MatchSingleLine`, `MatchCaseIndent`, `PartialSpacing`, `DotSpacing`, `BlankLines`, `DocstringFormat`, `ModuleDocstring`, `PreferChaining`, `OperatorSpacing`, `LambdaSpacing`, `AssignmentIndent`, `ControlStructureAlignment`, `TypeAliasFormat`, `ArrayLiteralFormat`, `MethodDeclarationFormat`, `TypeParameterFormat`, `CallArgumentFormat`, `ExhaustiveMatch`, `TestListNodoc`.

### Rule registry and configuration

`RuleRegistry` (`rule_registry.pony`) holds all known rules filtered by a `LintConfig`. The config uses a precedence chain: CLI flags > config file > rule default. The registry splits AST rules into `enabled_parse_ast_rules()` (PassParse) and `enabled_expr_ast_rules()` (PassExpr+), so the linter knows which rules need the expensive type-checking pass.

Configuration is hierarchical: a root `.pony-lint.json` plus optional subdirectory overrides. `ConfigResolver` merges them with proximity-first precedence (a subdirectory config overrides the root for files in that subtree).

### File discovery

`_discover()` (line 736) recursively finds `.pony` files, skipping `_corral/`, `_repos/`, and dot-prefixed directories. It respects `.gitignore` (when inside a git repo) and `.ignore` files. Subdirectory `.pony-lint.json` files are discovered during the walk and registered with the `ConfigResolver`.

### Exit codes

- `ExitSuccess` (0) — no diagnostics
- `ExitViolations` — diagnostics found but no errors
- `ExitError` — compilation errors or IO errors

---

## pony-doc (`tools/pony-doc/`)

### What it is

A documentation generator for Pony modules. It compiles a module, extracts a documentation IR from the AST, and generates output via a pluggable backend.

### Architecture

The pipeline is:

1. **Compile**: uses `Compiler.compile()` at `PassTraits` limit (line 104–106 in `main.pony`), which gives access to type information without full code generation.
2. **Extract**: `Extractor` (primitive in `extractor.pony`) walks the compiled `Program` and builds a documentation IR (`DocProgram`).
3. **Generate**: a `Backend` writes the IR to disk. Two backends exist: `MkDocsBackend` (generates MkDocs-compatible markdown) and `InfoBackend` (generates a custom info format).

### Documentation IR

The IR is a tree of Pony classes:

- `DocProgram`: name + list of `DocModule`
- `DocModule`: qualified name, docstring, public/private entities, source files
- `DocEntity`: kind (class/actor/trait/interface/primitive/struct), name, TQFN, type params, capability, provides list, docstring, members (constructors, fields, behaviours, functions), source location
- `DocMethod`: kind, name, capability, type params, params, return type, partial flag, docstring, source location
- `DocField`: kind, name, type, docstring, source location
- `DocType`: a sum type — `DocNominal`, `DocUnion`, `DocIntersection`, `DocTuple`, `DocArrow`, `DocThis`, `DocCapability`, `DocTypeParamRef`

### Type extraction

`_TypeExtractor` (`_type_extractor.pony`) converts AST type nodes into `DocType` IR values. It handles:

- `TK_NOMINAL`: extracts module, id, type args, cap, ephemeral. Resolves TQFN by walking up to the containing `TK_MODULE` and looking up the module's qualified name in a pre-built map.
- `TK_TYPEALIASREF`: similar to nominal but without a module child (indices shifted).
- `TK_TYPEPARAMREF`: type parameter references.
- `TK_UNIONTYPE`, `TK_ISECTTYPE`, `TK_TUPLETTYPE`: type lists.
- `TK_ARROW`: arrow types (left/right).
- Capability tokens (`TK_ISO`, `TK_TRN`, `TK_REF`, `TK_VAL`, `TK_BOX`, `TK_TAG`): extracted as `DocCapability`.

For default parameter values, `_TypeExtractor.get_default_value()` reads the source text directly (using `source_contents()` and position offsets) rather than using `source_span()`, because resolved type references carry AST children whose positions point to the definition site, not the use site.

### Filtering

`Filter` controls what gets documented:

- `has_nodoc(entity)`: skips entities with `// pony-doc: nodoc` comments
- `is_internal(name)`: skips names starting with `_`
- `is_private(name)`: identifies private entities (for `--include-private` flag)
- `is_test_module(qn)`: skips test modules from output

### MkDocs backend

`MkDocsBackend` (`mk_docs_backend.pony`) generates:

- `<name>-docs/docs/src/`: one markdown file per entity, plus module index pages
- `<name>-docs/docs/assets/`: CSS/JS assets
- `mkdocs.yml`: navigation structure and theme config
- `index.md`: home page with links to all modules

Entity pages include: kind, name, TQFN, type parameters, capability, provides list, docstring, constructors, public fields, behaviours, functions, and (optionally) private members.

---

## pony-lsp (`tools/pony-lsp/`)

### What it is

A Language Server Protocol (LSP) implementation for Pony. It communicates with editors over stdin/stdout using the LSP base protocol (JSON-RPC with `Content-Length` headers).

### Architecture

The server is built around three main actors:

1. **`LanguageServer`** (`language_server.pony`): the main actor managing LSP lifecycle, message dispatch, and workspace routing. It handles the LSP state machine (`_Uninitialized` → `_Initialized` → `_ShuttingDown`).

2. **`WorkspaceManager`** (`workspace/workspace_manager.pony`): an actor that handles all operations on a workspace. It maintains a map of module paths to `ModuleState`, triggers compilations, and routes LSP requests to the appropriate handler.

3. **`PonyCompiler`** (`compiler_notify.pony`): an actor wrapping the `pony_compiler` `Compiler` primitive to serialise compilation requests (libponyc is not fully thread-safe). It determines the standard library location automatically by finding the executable directory and adding `../packages` and `../../packages` relative to it.

### Message flow

The `Channel` (`channel.pony`) reads from stdin, parses LSP messages (requests, notifications, responses), and dispatches them to `LanguageServer.handle_message()`. The server then routes requests based on the method name:

- `textDocument/definition`, `textDocument/declaration`: both map to `goto_definition` (in Pony, declaration and definition are the same location)
- `textDocument/hover`: returns type information and docstrings
- `textDocument/references`: finds all references to a symbol
- `textDocument/rename`, `textDocument/prepareRename`: rename refactoring
- `textDocument/documentSymbol`, `textDocument/foldingRange`, `textDocument/selectionRange`: document structure
- `textDocument/signatureHelp`: parameter hints
- `textDocument/inlayHint`: inline type annotations
- `textDocument/typeDefinition`: jump to type definition
- `callHierarchy/incomingCalls`, `callHierarchy/outgoingCalls`: call hierarchy
- `typeHierarchy/supertypes`, `typeHierarchy/subtypes`: type hierarchy
- `workspace/symbol`: workspace-wide symbol search

### Initialization

On `initialize`, the server:

1. Extracts `serverOptions` from `initializationOptions`
2. Parses workspace folders from `workspaceFolders`, `rootUri`, or `rootPath`
3. Creates a `WorkspaceManager` and scans workspace folders for modules (via `WorkspaceScanner`)
4. Returns capabilities: `documentHighlightProvider`, `hoverProvider`, `declarationProvider`, `definitionProvider`, `typeDefinitionProvider`, `referencesProvider`, `renameProvider` (with `prepareProvider`), `diagnosticProvider`, `documentSymbolProvider`, `foldingRangeProvider`, `selectionRangeProvider`, `workspaceSymbolProvider`, `inlayHintProvider`, `signatureHelpProvider`, `typeHierarchyProvider`, `callHierarchyProvider`

On `initialized`, the server requests configuration from the client (if supported) and applies settings (ponypath, defines) to the compiler.

### Compilation model

The `PonyCompiler` actor queues compilation requests until settings are received. Once configured, it compiles modules at `PassFinaliser` (full compilation) and notifies the `WorkspaceManager` when done. The workspace then has type information available for IDE features.

Search order for module paths: installation paths first (prevents PONYPATH from overriding builtin, per ponylang/ponyc#3779), then PONYPATH, then workspace-specific paths (corral dependencies).

### Diagnostics

The server pulls diagnostics from the compiler. When a file is saved (`textDocument/didSave`), the workspace triggers a recompilation and publishes diagnostics via `textDocument/publishDiagnostics`.

---

## corral — The Package Manager (`/home/pony/aslacradio/ponylang/corral/`)

### What it is

Corral is Pony's package manager. It manages dependencies declared in `corral.json` files, fetches them from version control repositories (Git, Mercurial, Bazaar, SVN), and resolves version constraints using semantic versioning.

### Architecture

Corral is a Pony program with a clean separation of concerns:

- **`main.pony`**: CLI entry point. Parses arguments via the `cli` library, dispatches to the appropriate command.
- **`cmd/executor.pony`**: resolves bundle directories, creates `Project` and `Context` objects, runs the command.
- **`cmd/cmd_*.pony`**: individual commands (`add`, `clean`, `info`, `init`, `list`, `pack`, `remove`, `run`, `update`, `version`).
- **`bundle/`**: manages `corral.json` (bundle file) and `lock.json` (lock file) pairs.
- **`vcs/`**: version control abstraction (Git, Mercurial, Bazaar, SVN, local).
- **`semver/`**: semantic versioning — version parsing, range matching, and a dependency solver.

### Dependency resolution

Corral uses a **backtracking solver** (`semver/solver/solver.pony`) to resolve dependency constraints:

1. Start with a set of constraints (one per dependency).
2. For each constraint, find the first matching version from the artifact source (sorted highest-first).
3. If a version is found, activate it and add its transitive dependencies to the pending set.
4. If a new constraint conflicts with an existing pick, backtrack: walk up the tree, prune the conflicting subtree, and try the next compatible version.
5. If no solution is found, report the first conflict.

The solver uses `_Cell` objects to track the constraint tree. Each cell has a `parent`, `children`, `picks` (sorted list of candidate versions), and `garbage` flag for pruning.

### Version constraint parsing

`Constraints` (`cmd/constraints.pony`) parses version constraint strings:

- `=1.2.3`: exact version
- `>=1.2.3`, `>1.2.3`, `<=1.2.3`, `<1.2.3`: range constraints
- `^1.2.3`: caret (compatible with 1.2.x) — not fully implemented yet
- `~1.2.3`: tilde (approximately 1.2) — not fully implemented yet

Space-separated constraints are AND-ed together (e.g. `>=1.0.0 <2.0.0`).

### Fetching packages

The update command (`cmd/cmd_update.pony`) works as follows:

1. Load the project's `corral.json` and `lock.json`.
2. For each direct dependency, determine the best revision (lock revision > dep revision > "main").
3. For each dependency, run a chain of VCS operations: `sync_op` (clone or fetch) → `tag_query_op` (list tags) → `checkout_op` (checkout the revision).
4. After checkout, load the dependency's own `corral.json` and recursively load its transitive dependencies.
5. Once all deps are loaded, resolve version constraints against the collected tags, update the lock file, and re-checkout if the resolved revision differs from what was checked out.

### VCS abstraction

`VCS` is a trait with implementations for Git (`vcs/git.pony`), Mercurial (`vcs/hg_vcs.pony`), Bazaar (`vcs/bzr_vcs.pony`), SVN (`vcs/svn_vcs.pony`), and local repos (`vcs/none.pony`). Each provides `sync_op`, `tag_query_op`, and `checkout_op` that return `RepoOperation` objects — asynchronous operations that chain via callbacks.

For Git specifically:

- **Sync**: clones with `git clone --no-checkout <url> <path>` if the repo doesn't exist, or `git -C <path> fetch --tags` if it does.
- **Tag query**: runs `git -C <path> show-ref` and parses lines matching `refs/tags/`.
- **Checkout**: runs `git -C <path> reset --mixed <rev>` then `git -C <path> checkout-index -f -a --prefix=<workspace>/`.

### Locator

`Locator` (`bundle/locator.pony`) parses dependency locator strings into `repo_path`, `vcs_suffix` (`.git`, `.hg`, `.bzr`, `.svn`), and `bundle_path`. A locator like `github.com/ponylang/corral.git/lib` has `repo_path = "github.com/ponylang/corral"`, `vcs_suffix = ".git"`, `bundle_path = "lib"`.

### Lock file

The lock file (`lock.json`) records the exact revision (commit hash or tag) that was checked out for each dependency. On subsequent updates, the lock revision is preferred over re-resolving constraints, ensuring reproducible builds. The `base_bundle.dep_revision()` method looks up the lock revision for a given locator.

---

## Open Questions

1. **Why does the ponyc driver exist at all?** The separation of driver and compiler is unusual. The stated reason is memory: the compiler's LLVM IR and AST allocations are large, and running the linker in a separate process gives it a clean address space. But the driver could also just `exec()` the compiler and have the compiler `exec()` ponylink — that would also free memory. The current design (fork + pipe) allows the driver to clean up temporary files if the compiler or linker fails, which `exec()` alone can't do.

2. **What is the `pony_compiler` library's relationship to libponyc?** The library is a thin Pony wrapper around libponyc's C API. It doesn't reimplement any compiler logic — it calls `program_load()`, `ast_passes_program()`, `module_done()`, etc. The `CompileSession` class is the key abstraction: it owns a `pass_opt_t*` and can resume compilation to a higher pass. This is what makes pony-lint's two-phase approach possible.

3. **How does pony-lsp handle incremental compilation?** The source shows that `WorkspaceManager` triggers full recompilation on `didSave`, but the details of caching and invalidation are in `ModuleState` (not fully explored here). The `_compile_run` counter and `_awaiting_compilation_for` map suggest some mechanism for tracking which files changed during a compilation run.

4. **What is the `pony-dep` tool?** There's a `tools/pony-dep/` directory with a full package manager implementation (config parser, archive encoder/decoder, SHA256, content hashing, dependency resolution). This appears to be a newer or alternative package manager, possibly intended to replace or supplement corral. It has its own `corral.json`, config format, and archive format. The relationship between `pony-dep` and `corral` is not documented in the source.

5. **Why does corral use a backtracking solver instead of a simpler algorithm?** The solver handles transitive dependencies with potential conflicts. A simple "pick highest compatible version" algorithm would fail when two dependencies require incompatible versions of a third. The backtracking approach tries alternatives when a conflict is detected. However, the solver has no conflict-directed backjumping or clause learning — it's basic chronological backtracking, which could be exponential in pathological cases.

6. **What is `pony-mutate`?** There's a `tools/pony-mutate/` directory with mutation testing support (coverage tracking, mutant generation, Stryker report format). This integrates with ponyc's `--mutate` flag, which instruments the generated code with mutation operators. The tool runs the test suite against each mutant and reports which ones were killed.

---

## Summary of Key Insights

1. **ponyc is two programs, not one.** The driver (`src/ponyc/main.cc`) is a process manager that spawns `ponyc-compiler` and `ponylink` as separate processes. This exists to free the compiler's memory before linking, and to allow the driver to clean up temporary files on failure. The handoff protocol uses a pipe and NUL-terminated strings.

2. **The shared `pony_compiler` library is the foundation for all tools.** It wraps libponyc's C API in Pony and provides `CompileSession` — a resumable compilation session that lets tools stop at `PassParse` for syntax-only checks, then continue to `PassExpr` for type-aware analysis. This is how pony-lint avoids the cost of full type-checking when it's not needed.

3. **pony-lint's two-phase architecture is driven by GC pressure.** The linter processes one module per actor behavior call so the garbage collector can collect each module's `Program val` (and its C-level AST) before the next compilation. Without this, repos with many modules would accumulate all ASTs in memory.

4. **corral's dependency solver is a backtracking algorithm, not a simple version picker.** It handles transitive dependencies with potential conflicts by walking up the constraint tree and trying alternative versions when a conflict is detected. The lock file records exact revisions for reproducibility.

5. **The Pony tools ecosystem is unusually clean.** Each tool has a clear responsibility, they share a common compilation library, and the architecture (especially the driver/compiler/linker separation and the resumable compile session) shows careful thought about memory management and performance.