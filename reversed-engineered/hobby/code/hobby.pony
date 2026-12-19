"""
# Hobby

A simple HTTP web framework for Pony, powered by
[Stallion](https://github.com/ponylang/stallion).

## Quick Start

Create an `Application`, register routes with `.>` chaining, call
`build()` to compile the routes, and pass the result to `Server`:

```pony
use hobby = "hobby"
use stallion = "stallion"
use "net"

actor Main is hobby.ServerNotify
  let _env: Env

  new create(env: Env) =>
    _env = env
    let auth = TCPListenAuth(env.root)
    let app = hobby.Application
      .> get("/", {(ctx) =>
        hobby.RequestHandler(consume ctx)
          .respond(stallion.StatusOK, "Hello!")
      } val)

    match app.build()
    | let built: hobby.BuiltApplication =>
      hobby.Server(auth, built, this
        where host = "localhost", port = "8080")
    | let err: hobby.ConfigError =>
      env.err.print(err.message)
    end

  be listening(server: hobby.Server,
    host: String, service: String)
  =>
    _env.out.print("Listening on " + host + ":" + service)
```

## Architecture

Hobby is built on the **build-then-freeze** pattern:

1. `Application` (ref) — mutable route builder. Register routes,
   interceptors, and groups.
2. `Application.build()` — validates configuration, compiles routes into
   a segment trie, and freezes into a `BuiltApplication` (val).
3. `Server` — accepts a `BuiltApplication` and starts listening.

This split prevents bugs by making it impossible to serve with an
unvalidated route tree. The `BuiltApplication` is an opaque proof token
with no public methods — it exists solely to prove that configuration
was valid.

## Routing

Routes use a segment trie with two kinds of dynamic segments:

- **Named parameters** (`:name`): match a single path segment.
- **Wildcard parameters** (`*name`): match everything from that point
  forward, must be the last segment.

Static routes have priority over parameter routes at the same position.
Trailing slashes are normalized.

## Interceptors

Request interceptors short-circuit requests before the handler is created.
Response interceptors run after the handler responds, before the response
goes to the wire. All interceptors are pre-computed at build time and
concatenated with accumulated path interceptors, so lookup is
zero-allocation.

## Static File Serving

Serve files from a directory using `ServeFiles`. Small files are served
with `Content-Length`; large files use chunked streaming. HEAD requests
are optimized. Path traversal is prevented by Pony's `FilePath` capability
system.
"""