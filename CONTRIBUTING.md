# Contributing

Thanks for your interest in improving the Pony web framework.

## Before you start

- Open an issue first for anything beyond a small fix, so we can agree on the
  change before you spend time on it.
- Read the architecture note (`ARCHITECTURE.md`) to see where a change fits.

## Building and testing

Build with ponyc 0.78.2 or later and OpenSSL 3.x headers:

```sh
ponyc --debug -Dopenssl_3.0.x -o /tmp/test packages/<pkg> -p packages
cd packages/<pkg> && /tmp/test/<pkg> --sequential
```

Run the tests from the package directory: some tests load fixture files (SSL
certificates, templates) with relative paths.

There is no linting gate. The build and the tests are what matter.

## Code style

- Pure Pony where possible. C FFI only behind small `_driver` shims, and keep the
  FFI boundary audited for capability safety.
- Write docstrings and comments plainly: say the fact, stop.
- Keep packages small and focused. A change that touches five packages to add one
  feature is a signal the boundary is wrong.

## Pull requests

- One logical change per pull request.
- Include a test for the change, or explain why one is not practical.
- Update the relevant README and CHANGELOG if the change is user-facing.
- Keep the commit history readable; squash fixup commits before requesting review.

## License

By contributing, you agree that your contributions are licensed under the MIT
license.