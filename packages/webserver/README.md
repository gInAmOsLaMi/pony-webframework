# webserver

The HTTP framework: a router with route parameters and wildcards, request and
response interceptors, signed cookies, static file serving, and an HTTP server
built on the `http` package.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use webserver = "webserver"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Dependencies

OpenSSL 3.x development headers, for TLS. The `http` package (a dependency) links
against it.

## Usage

```pony
use webserver = "webserver"
use http = "http"
use "net"

actor Main is webserver.ServerNotify
  new create(env: Env) =>
    let auth = TCPListenAuth(env.root)
    let app = webserver.Application
      .>get("/", {(ctx) =>
        webserver.RequestHandler(consume ctx)
          .respond(http.StatusOK, "Hello!")
      } val)

    match app.build()
    | let built: webserver.BuiltApplication =>
      webserver.Server(auth, built, this, "localhost", "8080")
    | let err: webserver.ConfigError =>
      env.err.print(err.message)
    end

  be listening(server: webserver.Server, host: String, service: String) =>
    None
```

Most apps use the `webapp` package, which wraps this one in a simpler scaffold.
Reach for `webserver` directly when you need interceptors, route groups, or
signed cookies.