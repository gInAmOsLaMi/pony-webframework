# bytarrays

Immutable byte sequences with efficient concatenation and slicing for Pony. The
`ValBytes` interface is the common view; `ByteArrays` is the concrete array.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use bytarrays = "bytarrays"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use bytarrays = "bytarrays"

actor Main
  new create(env: Env) =>
    let a = bytarrays.ByteArrays()
    let b = a + bytarrays.ByteArrays("world")
    // concatenation and slicing are zero-copy where possible
```

The package defines `ValBytes` (the read interface), `ByteArrays` (the concrete
array), and the capability interfaces `Trimmable`, `CopyToable`, and
`ReadAsNumerics`. The `templates` package uses it for byte-level template
handling.