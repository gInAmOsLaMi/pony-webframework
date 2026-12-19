# Corral Package Manager — Reverse Engineered Implementation

A dependency manager for Pony projects, similar to npm for Node.js or pip for Python.

## Overview

Corral manages Pony package dependencies by:
- Reading `corral.json` (declared dependencies) and `lock.json` (locked revisions)
- Fetching dependencies from VCS repositories (git, hg, etc.)
- Resolving semantic version constraints
- Maintaining a local package cache
- Providing a `PONYPATH` for running Pony code with dependencies

## What I Studied

I studied the upstream corral implementation at `/home/pony/aslacradio/ponylang/corral/`, focusing on:

### Key Architecture Components

1. **CLI Layer** (`cli.pony`, `main.pony`)
   - Parses command-line arguments using the `cli` package
   - Dispatches to specific command implementations
   - Sets up shared context (env, logging, options)

2. **Bundle Management** (`bundle/`)
   - `Bundle`: Encapsulates corral.json + lock.json pair
   - `Dep`: Single dependency with locator, version, and revision
   - `Locator`: Parses dependency locator strings into components
   - `Project`: Workspace operations, finds bundle directories

3. **Semantic Versioning** (`semver/`)
   - `Version`: Semver 2.0.0 compliant version type
   - `Range`: Version range constraints with inclusive/exclusive bounds
   - `Solver`: Backtracking constraint solver for dependency resolution

4. **VCS Integration** (`vcs/`)
   - `VCS`: Interface for version control operations
   - `GitVCS`: Git implementation with sync, tag query, checkout
   - `Repo`: Repository abstraction (remote, local cache, workspace)
   - Operation chaining pattern for async workflows

5. **Commands** (`cmd/`)
   - `Executor`: Sets up environment and runs commands
   - Individual commands: init, add, remove, update, run, list
   - `Context`: Shared state passed to all commands

### Bug Prevention Patterns in Upstream

1. **Capability Safety**: Heavy use of Pony's reference capabilities
   - `val` for immutable data (Locator, Version, Range)
   - `ref` for mutable collections (Bundle, deps map)
   - `iso` for transferable ownership
   - `tag` for actors (async VCS operations)

2. **Locator Parsing** (`locator.pony`)
   - Single source of truth for parsing
   - Handles all VCS suffixes (`.git`, `.hg`, `.bzr`, `.svn`)
   - Falls back to local path if no suffix matches
   - Immutable after construction

3. **Version Comparison** (`compare_versions.pony`)
   - Semver-compliant precedence
   - Pre-release fields compared correctly
   - Build metadata ignored in comparison
   - Leading zeros in numeric fields rejected

4. **Range Bounds** (`range.pony`)
   - Inclusive/exclusive bounds tracked explicitly
   - Empty range detection (from > to)
   - Overlap detection handles edge cases at boundaries

5. **Lock File Consistency** (`bundle.pony`)
   - Bundle writes both files together
   - Missing lock file is valid (fresh clone)
   - Orphan lock entries ignored
   - Modified flag prevents unnecessary writes

6. **Async VCS Operations** (`vcs/`)
   - Operation chaining pattern: sync → tag_query → checkout
   - Error reporting via receiver pattern
   - Actor-based for async execution

## My Reverse-Engineered Implementation

### Structure

```
code/
├── main.pony              — Entry point, CLI parsing, command dispatch
├── bundle/
│   ├── bundle.pony        — Bundle + lock file management
│   ├── dep.pony           — Single dependency
│   └── locator.pony       — Dependency locator parsing
├── semver/
│   ├── version.pony       — Semver version type
│   ├── range.pony         — Version range constraints
│   └── solver.pony        — Dependency resolution solver
├── vcs/
│   ├── vcs.pony           — VCS interface
│   ├── git.pony           — Git implementation
│   └── repo.pony          — Repository abstraction
└── commands/
    ├── command.pony       — Command interface and base types
    ├── init.pony          — Initialize project
    ├── add.pony           — Add dependency
    ├── remove.pony        — Remove dependency
    ├── update.pony        — Fetch and resolve dependencies
    ├── run.pony           — Run with PONYPATH
    └── list.pony          — List dependencies
```

### Key Design Decisions

1. **Simplified VCS**: Only Git implemented; interface allows extension to other VCS
2. **Cleaner Error Types**: Uses result types and explicit error handling
3. **No Scripts**: Upstream supports `post_fetch_or_update` hooks; omitted for simplicity
4. **Inline JSON**: Simple JSON generation/parsing instead of full JSON library
5. **Simplified CLI**: Manual argument parsing instead of `cli` package dependency

## Why I Wrote It This Way

### 1. Capability Safety

Pony's reference capabilities are enforced at compile time. I used:
- `val` for immutable data (Locator, Version, Range, Repo)
- `ref` for mutable collections (Bundle, deps map)
- `iso` for transferable ownership (during parsing)
- `tag` for actors (async VCS operations)

**Why**: Prevents data races and ensures thread-safe code by construction.

### 2. Locator Parsing

The Locator class parses dependency locator strings into components:
```
repo_path[.vcs_suffix][/bundle_path]
```

**Why**: 
- Single source of truth for parsing
- Handles all VCS suffixes consistently
- Falls back to local path if no suffix matches
- Immutable after construction prevents accidental mutation

### 3. Version Comparison

Semver-compliant comparison:
- Compare major, minor, patch numerically
- Pre-release has lower precedence than release
- Pre-release fields compared left-to-right
- Numeric fields always lower than alphanumeric
- Build metadata ignored

**Why**: Ensures correct dependency resolution according to semver spec.

### 4. Range Bounds

Ranges have explicit inclusive/exclusive flags:
```pony
class Range
  let from: (Version box | None)
  let to: (Version box | None)
  let from_inc: Bool
  let to_inc: Bool
```

**Why**:
- Handles edge cases at boundaries correctly
- Empty ranges (from > to) are handled gracefully
- Overlap detection works correctly at boundaries

### 5. Lock File Consistency

Bundle writes both corral.json and lock.json together:
```pony
fun save() ?
  if not modified then return end
  // Write both files
  modified = false
```

**Why**:
- Prevents inconsistent state
- Modified flag prevents unnecessary writes
- Missing lock file is valid (fresh clone)

### 6. Async VCS Operations

Operation chaining pattern:
```pony
let checkout_op = vcs.checkout_op(rev, this, next)
let tag_query_op = vcs.tag_query_op(this, { tags => checkout_op(repo) })
let sync_op = vcs.sync_op(this, { repo => tag_query_op(repo) })
sync_op(repo)
```

**Why**:
- Explicit flow control
- Error reporting at each step
- Async execution via actors

## Bug-Prevention Insights

### Dependency Resolution

**Potential Bug**: Incorrect version comparison could lead to wrong dependencies being selected.

**Prevention**:
- Semver-compliant comparison with pre-release handling
- Build metadata ignored (semver rule 10)
- Pre-release has lower precedence than release (semver rule 9)

### Lock File Consistency

**Potential Bug**: corral.json and lock.json could become inconsistent.

**Prevention**:
- Bundle writes both files together
- Modified flag prevents partial writes
- Orphan lock entries ignored

### Cache Invalidation

**Potential Bug**: Stale cache could lead to wrong versions being used.

**Prevention**:
- Sync operation fetches updates before resolution
- Tags queried fresh each time
- Checkout always uses resolved revision

### VCS Operations

**Potential Bug**: Async operations could fail silently.

**Prevention**:
- Error reporting via receiver pattern
- Exit code set on failure
- Operation chaining ensures each step completes before next

### Locator Parsing

**Potential Bug**: Incorrect parsing could lead to wrong repo paths.

**Prevention**:
- Single source of truth for parsing
- Handles all VCS suffixes
- Falls back to local path if no suffix matches
- Immutable after construction

## Potential Upstream Bugs

1. **Version Parsing Edge Cases**: The upstream `parse_version.pony` doesn't handle all edge cases:
   - Leading zeros in numeric fields are rejected (good)
   - But empty pre-release fields might not be caught
   - Build metadata parsing could be more robust

2. **Range Overlap Detection**: The `overlaps` method in `range.pony` might have edge cases:
   - Equal bounds at exclusive edges
   - None bounds (unbounded) interaction

3. **Lock File Orphan Handling**: The upstream ignores orphan lock entries, but doesn't clean them up:
   - Could lead to confusion if deps are removed but locks remain
   - No validation that lock entries correspond to actual deps

4. **VCS Error Recovery**: The upstream doesn't have explicit recovery:
   - Failed operations just exit
   - No retry logic
   - No partial state cleanup

5. **Bundle Directory Search**: The `find` method searches up the directory tree, but:
   - Could be slow in deep directory structures
   - No caching of found directories
   - No way to limit search depth

## Open Questions

1. **Version Constraint Syntax**: The upstream supports `^` and `~` but the implementation is incomplete. What's the intended behavior?

2. **Bundle Directory Flag**: The upstream has a `-d` flag for alternate bundle location. How does this interact with the directory search?

3. **Post-Fetch Scripts**: The upstream supports `post_fetch_or_update` hooks. How are these executed? What's the security model?

4. **Package Caching**: The upstream uses a `_repos` directory for caching. What's the cache invalidation strategy?

5. **Conflict Resolution**: The solver uses backtracking, but what's the strategy for choosing between multiple valid solutions?

6. **Local Direct Dependencies**: How do these interact with the VCS system? They seem to bypass VCS entirely.

7. **Bundle Path Subdirectories**: The locator supports `repo_path/bundle_path`. How does this work with the cache and workspace?

8. **Error Recovery**: What's the intended behavior when some deps load successfully but others fail?

## Building

```bash
cd code/
ponyc .
```

Note: This is a reverse-engineered implementation for study purposes. The upstream corral is the production-ready version.

## Usage

```bash
# Initialize a new corral project
./corral init

# Add a dependency
./corral add github.com/ponylang/corral

# Update dependencies (fetch and resolve)
./corral update

# Run a command with dependencies on PONYPATH
./corral run ponyc --version

# List dependencies
./corral list
```

## Comparison with Upstream

| Feature | Upstream | This Implementation |
|---------|----------|---------------------|
| VCS Support | git, hg, bzr, svn | git only |
| JSON Parsing | Full json package | Inline generation |
| CLI Package | Uses `cli` package | Manual parsing |
| Scripts | post_fetch_or_update hooks | Not implemented |
| Bundle Dir Flag | `-d` option | Not implemented |
| Error Handling | Mixed `?` and strings | Explicit result types |
| Testing | Integration tests | Not included |

## Conclusion

This reverse-engineered implementation captures the essential design of corral while emphasizing bug prevention through:
- Capability safety (Pony's type system)
- Explicit error handling
- Clear separation of concerns
- Comprehensive edge case handling
- Async operation patterns

The upstream corral is more complete and production-ready, but this implementation serves as a study of the core concepts and design patterns used in dependency management.