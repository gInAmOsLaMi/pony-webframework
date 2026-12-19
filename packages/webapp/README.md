# webapp

The application scaffold for the Pony web framework: an `App` that holds a router,
a server config, and a fluent route-registration API, with `run()` to start the
HTTP server.

## Status

Beta. The API is stable for the routes and server lifecycle it covers; the
middleware and interceptor surface is exercised by the examples but not yet
frozen.

## Installation

This package is consumed with `PONYPATH` or `ponyc -p`, not corral.

* Clone or copy the `pony-webframework` repository.
* Point `PONYPATH` at its `packages/` directory, or pass `-p packages` to `ponyc`.
* `use webapp = "webapp"` to include this package.
* `ponyc -p packages your-app.pony` to compile your application.

Consume with the aliased form `use webapp = "webapp"`; the non-aliased
`use "webapp"` form does not resolve reliably on some ponyc versions when
consumed from a subdirectory.

## Dependencies

OpenSSL 3.x development headers, for the TLS support in the `http` and `webserver`
packages that `webapp` builds on.

## Usage

```pony
use webapp = "webapp"
use "net"

actor Main is webapp.Notify
  new create(env: Env) =>
    let app = webapp.App(env, "3000")
      .>get("/", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        h.respond(webapp.StatusOK, "<h1>Hello!</h1>")
      } val)
      .>get("/users/:id", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        h.respond(webapp.StatusOK, "user " + h.param("id")?)
      } val)
      .>static("/public", "./public")
    app.run(this)

  be started(port: String) => None
  be failed(reason: String) => None
```

The package re-exports the types a handler needs (`RequestHandler`,
`HandlerContext`, `HandlerFactory`, `Status`, `StatusOK`, `Headers`, `Server`), so
an app does not have to import the lower packages directly.

See the `examples/` directory at the repository root for runnable apps.