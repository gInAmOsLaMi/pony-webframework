# Corral Package Manager — Reverse Engineered Implementation

A dependency manager for Pony projects, similar to npm for Node.js or pip for Python.

## Overview

Corral manages Pony package dependencies by:
- Reading `corral.json` (declared dependencies) and `lock.json` (locked revisions)
- Fetching dependencies from VCS repositories (git, hg, etc.)
- Resolving semantic version constraints
- Maintaining a local package cache
- Providing a `PONYPATH` for running Pony code with dependencies

## Architecture

```
corral/
├── main.pony           — Entry point, CLI dispatch
├── cli.pony            — Command-line argument parsing
├── bundle/             — Package bundle management
│   ├── bundle.pony     — Bundle + lock file pair
│   ├── dep.pony        — Single dependency
│   ├── locator.pony    — Dependency locator parsing
│   ├── project.pony    — Project workspace operations
│   └── files.pony      — Standard file/directory names
├── semver/             — Semantic versioning
│   ├── version.pony    — Version type
│   ├── range.pony      — Version range constraints
│   └── solver.pony     — Dependency resolution
├── vcs/                — Version control integration
│   ├── vcs.pony        — VCS interface
│   ├── git.pony        — Git implementation
│   ├── repo.pony       — Repository abstraction
│   └── operation.pony  — Operation chaining
└── commands/           — Command implementations
    ├── command.pony    — Command interface
    ├── update.pony     — Fetch/update dependencies
    ├── add.pony        — Add dependency
    ├── remove.pony     — Remove dependency
    ├── run.pony        — Run with PONYPATH
    └── list.pony       — List dependencies
```

## Key Design Decisions

### 1. Explicit Error Handling

Upstream uses Pony's `?` error monad extensively. This implementation:
- Returns explicit result types where possible
- Uses `Either[E, A]` patterns for recoverable errors
- Avoids `try/catch` where types can encode success/failure

### 2. Capability Safety

Pony's reference capabilities are enforced at compile time:
- `val` for immutable data (Locator, Version, Range)
- `ref` for mutable collections (Bundle, deps map)
- `iso` for transferable ownership (during parsing)
- `tag` for actors (async VCS operations)

### 3. Separation of Concerns

- **Locator** — Pure parsing, no side effects
- **Bundle** — File I/O, encapsulates corral.json + lock.json
- **Solver** — Pure constraint resolution
- **VCS** — Async operations via actors

### 4. Bug Prevention Patterns

**Locator Parsing:**
- Single source of truth for parsing
- Handles all VCS suffixes (`.git`, `.hg`, `.bzr`, `.svn`)
- Falls back to local path if no suffix matches

**Version Comparison:**
- Semver-compliant precedence
- Pre-release fields compared correctly
- Build metadata ignored in comparison

**Range Bounds:**
- Inclusive/exclusive bounds tracked explicitly
- Empty range detection
- `from > to` produces empty range, not error

**Lock File Consistency:**
- Bundle always writes both files atomically
- Missing lock file is valid (fresh clone)
- Orphan lock entries ignored

## Differences from Upstream

1. **Simplified VCS** — Only Git implemented; interface allows extension
2. **No scripts** — Upstream supports `post_fetch_or_update` hooks
3. **No bundle dir flag** — Upstream has `-d` for alternate bundle location
4. **Cleaner error types** — Uses result types instead of bare strings

## Building

```bash
ponyc code/
```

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