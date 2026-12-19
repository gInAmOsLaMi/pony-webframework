# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/), and the project adheres to
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- The standalone Pony web framework: `webapp` (app scaffold), `webserver` (HTTP
  framework), `http` (HTTP/1.x vocabulary), `templates` (auto-escaping HTML),
  `webui` (UI components), `websocket` (RFC 6455), `webauth` (passwords and
  sessions), `dbquery` (PostgreSQL queries), `pgclient` (libpq wrapper),
  `hotreload` (inotify watcher), `hotreload-server` (hot-reload dev server), and
  `bytarrays` (byte arrays).
- A hello-world example (`examples/hello-world`), a webui example
  (`examples/webui-demo`), and a hot-reload dev server example
  (`examples/hot-reload-dev`).
- A build script (`build.sh`) that compiles the examples into `build/`.
- `pony-new`, a generator that scaffolds a new app with one command
  (`pony-new myapp`), installed with `tools/install.sh`.
- Producer-driven streaming responses in `webserver`:
  `RequestHandler.start_streaming_producer` hands an actor
  `StreamingProducer` to the connection, which pumps chunks through the
  existing chunked encoder under a counting send window, pauses on TCP
  backpressure (`throttled`/`unthrottled`), completes on `done`, and
  aborts by closing the connection on `failed` (a partial stream cannot
  carry a status line).

### Notes

- Linux only. The framework uses inotify (hot reload) and the system's OpenSSL
  and PostgreSQL libraries. Linking the SSL packages (`http`, `webserver`,
  `webapp`, `webauth`, `websocket`) needs the OpenSSL development files present
  (`libssl-dev` on Debian/Ubuntu, `openssl-dev` on Alpine); without them the
  build fails at link with `unable to find -lssl/-lcrypto`.
- Consumed with `PONYPATH` or `ponyc -p packages`; there is no corral package.