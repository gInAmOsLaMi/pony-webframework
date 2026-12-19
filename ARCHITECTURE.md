# Architecture

How the Pony web framework is put together, and why.

## The shape

The framework is a set of small, focused packages that compose. Each package does
one job and depends only on the packages below it:

```
your app
  └── webapp (app scaffold: routes + server + config)
        ├── webserver (HTTP framework: router, middleware, cookies)
        │     ├── http (HTTP/1.x: request, response, headers)
        │     ├── templates (auto-escaping HTML)
        │     │     └── bytarrays (byte arrays)
        │     └── websocket (RFC 6455)  [optional]
        ├── webauth (passwords + sessions)  [optional]
        ├── dbquery (PostgreSQL queries)  [optional]
        │     └── pgclient (libpq wrapper)
        └── hotreload-server (dev server)  [optional]
              └── hotreload (inotify watcher)
```

The lower packages (`http`, `templates`, `bytarrays`, `pgclient`, `hotreload`)
are the vocabulary and the machinery. The upper packages (`webserver`, `webapp`,
`webui`, `webauth`, `dbquery`, `hotreload-server`) are the conveniences. Most
apps start at `webapp` and reach down only when they need something specific.

## Why packages, not one big package

A web framework tempting to grow into one package resists it here. Each package
has a single reason to change:

- `http` changes when the HTTP message format changes.
- `templates` changes when the escaping rules or syntax change.
- `webserver` changes when routing or middleware changes.
- `webauth` changes when the hashing or session format changes.

Keeping them apart means a change to one does not force a rebuild or a review of
the others, and an app that does not need a package does not carry it.

## Pure Pony, with small FFI boundaries

Most of the framework is pure Pony. The exceptions are the packages that wrap a
system library:

- `pgclient` wraps libpq (PostgreSQL).
- `hotreload` wraps inotify (the Linux file-change interface).
- `http` and `webserver` use OpenSSL for TLS.

Each FFI boundary is a small `_driver` shim, and each is audited for capability
safety: C must not mutate Pony data through a `val`, `box`, or `tag` reference.
The one known pattern is `.cpointer()`, which returns a `tag` pointer even for a
mutable buffer; the underlying buffers are genuinely `ref`, so there is no actual
violation, and the pattern is tracked rather than worked around.

## Concurrency model

Pony's actors give the framework its concurrency. A request is handled by an
actor; shared mutable state (the hot-reload flag, the database connection) lives
on an actor and is reached by message, not by shared reference. There are no
locks and no data races, because the type system forbids sharing mutable state
across actors without moving it.

The cost is that some things are asynchronous where a threaded framework would
make them synchronous. The `/__reload` handler, for example, messages the reload
flag and responds when the answer arrives, rather than reading a shared bool. This
is the price of actor safety, and it is a good one.

## What is deliberately not here

- **No corral.** The framework is consumed with `PONYPATH` or `ponyc -p packages`.
  This keeps it self-contained and avoids a dependency on the corral tool.
- **No ORM.** `dbquery` is a query layer over raw SQL, not an object-relational
  mapper. Bind parameters are not exposed by the underlying driver, so user values
  are escaped at the call site. This is stated, not hidden.
- **No LiveView.** The hot-reload mechanism is polling. DOM patching over a
  WebSocket is a future enhancement; a working auto-refresh beats a half-built
  patcher.
- **No Windows or macOS support.** inotify is Linux-only, and the SSL and
  PostgreSQL bindings assume a Unix environment.