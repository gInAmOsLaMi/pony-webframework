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

### Notes

- Linux only. The framework uses inotify (hot reload) and the system's OpenSSL
  and PostgreSQL libraries.
- Consumed with `PONYPATH` or `ponyc -p packages`; there is no corral package.