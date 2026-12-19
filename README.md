# pony-webframework

A full-stack web framework for [Pony](https://www.ponylang.io/), written in pure
Pony. It composes an HTTP server, a router, auto-escaping templates, a WebSocket
server, password hashing, session cookies, a PostgreSQL data layer, reusable UI
components, and a hot-reload dev server — all in one self-contained package set
with no external dependencies beyond the Pony standard library and the system's
OpenSSL and PostgreSQL libraries.

Pony is a compiled, actor-safe language: no data races, no garbage-collection
pauses, no runtime. A program that compiles runs without crashing. This framework
brings that edge to web development — the ergonomics of a modern web framework
with the speed and safety of a compiled language.

## Quick start

```sh
# Scaffold a new app with the generator
./tools/install.sh          # installs pony-new to ~/.local/bin
export PATH="$HOME/.local/bin:$PATH"
pony-new myapp
cd myapp && ./build.sh && ./bin/myapp
# open http://localhost:3000/

# Or build the bundled hello-world demo
./build.sh hello-world
./build/hello-world/hello-world
curl http://localhost:3000/
# -> <h1>Hello from the Pony web framework!</h1>
```

## Write an app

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
      .>get("/hello/:name", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        h.respond(webapp.StatusOK, "Hello, " + h.param("name")? + "!")
      } val)
    app.run(this)

  be started(port: String) => None
  be failed(reason: String) => None
```

Build it with `ponyc -p packages your-app.pony` and run it.

## What's in the box

| Package | What it does |
|---|---|
| `webapp` | the app scaffold: router + server + config + fluent routes + static files |
| `webserver` | the HTTP framework: routes, middleware, interceptors, signed cookies, static serving |
| `http` | the HTTP/1.x vocabulary: request, response, headers, status codes, parsing |
| `templates` | auto-escaping HTML templates with context-sensitive output |
| `webui` | reusable UI components (a template + props) and page layouts |
| `websocket` | a WebSocket server (RFC 6455) |
| `webauth` | password hashing (PBKDF2-SHA256) and HMAC-signed session cookies |
| `dbquery` | a friendly PostgreSQL query layer (rows, columns, callbacks) |
| `pgclient` | the PostgreSQL client (libpq FFI wrapper) |
| `hotreload` | an inotify file watcher |
| `hotreload-server` | a hot-reload dev server: edit a file, the browser refreshes |
| `bytarrays` | byte arrays with efficient zero-copy concatenation and slicing |

## Create a web UI

Build a page from reusable components and serve it. A component is a template
plus props; a view is a layout plus a body; the server serves the result.

```pony
use webapp = "webapp"
use webui = "webui"
use "net"
use "files"

actor Main is webapp.Notify
  new create(env: Env) =>
    try
      let auth = FileAuth(env.root)
      // A card component: a template + props (auto-escaped).
      let card = webui.Component.from_file(
        FilePath(auth, "./templates/card.html"))?
        .prop("heading", "Hello")
        .prop("content", "World")
      // The page: a layout + the card as the body.
      let page = webui.View.from_file(
        FilePath(auth, "./templates/layout.html"))?
        .prop("title", "My page")
        .body(card.render()?)
      let html: String val = page.render()?
      // Serve it.
      let app = webapp.App(env, "3000")
        .>get("/", {(ctx) =>
          let h = webapp.RequestHandler(consume ctx)
          h.respond(webapp.StatusOK, html)
        } val)
      app.run(this)
    end

  be started(port: String) => None
  be failed(reason: String) => None
```

`prop` values are auto-escaped by the `templates` package, so user input is safe
by default. See `examples/webui-demo/` for a complete runnable example with a
layout, components, and styling.

## Hot reload

Edit a template and see it update in the browser automatically — no recompile for
template changes.

```sh
./build.sh hot-reload-app
cd examples/hot-reload-app
../../build/hot-reload-app/hot-reload-app
# open http://localhost:3000/, edit templates/home.html, see it refresh
```

The app reads its templates at runtime (on every request) and watches the
`templates/` directory; when a template changes, the browser reloads and shows
your edit. **No rebuild needed for template changes.**

### The honest limit

Pony is a **compiled** language, so you cannot hot-swap `.pony` code in a running
process (unlike an interpreted language). Editing a `.pony` file requires a
rebuild (`./build.sh`) and restart. But templates are data, read at runtime, so
editing a `.html` template and refreshing the browser shows your change instantly.
That is the realistic hot reload for a compiled language: fast feedback for the
templates you edit most, a rebuild for the code that changes less often.

See `examples/hot-reload-app/` for a complete runnable example.

## Building

Requirements:

- [ponyc](https://github.com/ponylang/ponyc) 0.78.0 or later
- OpenSSL development headers (`libssl-dev` / `openssl-devel`). The build
  scripts auto-detect your OpenSSL version (1.1.x, 3.0.x, or 4.0.x) and pick the
  matching SSL backend; override with `SSL_FLAG` if needed.
- PostgreSQL development headers (`libpq-dev` / `postgresql-devel`) — only if you
  use `dbquery` / `pgclient`

Build with:

```sh
ponyc --debug -Dopenssl_3.0.x -o your-app your-app.pony -p packages
```

The `-Dopenssl_X.Y.x` flag selects the SSL backend that the `net` package links
against. The bundled `build.sh` and the generated app `build.sh` auto-detect it
from your installed OpenSSL, so you usually do not need to set it by hand. There
is no Corral; the framework is consumed with `PONYPATH` or `ponyc -p packages`.

### Portability

The framework is designed to build on any standard ponyc 0.78.x install, not just
a specific build. It avoids compiler-version-specific library methods, so a clone
on a different machine builds the same way. If a build fails on an unfamiliar
method, check that your ponyc is 0.78.0 or later and that your OpenSSL matches the
selected SSL backend (`SSL_FLAG`).

## Running the tests

Each package has a test suite. Run them from the package directory (some tests
load fixture files with relative paths):

```sh
cd packages/webserver && ../../../build/webserver/webserver --sequential
```

Or build and run a package's tests directly:

```sh
ponyc --debug -Dopenssl_3.0.x -o /tmp/test webserver -p packages
cd packages/webserver && /tmp/test/webserver --sequential
```

## Platform

Linux only. The framework uses inotify (for hot reload) and the system's OpenSSL
and PostgreSQL libraries. It does not run on Windows or macOS without porting
those pieces.

## Architecture

The framework is a set of small, focused packages that compose:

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

Every package is pure Pony except the ones that wrap a system library
(`pgclient` wraps libpq, `hotreload` wraps inotify, `http`/`webserver` use
OpenSSL for TLS). The FFI boundaries are small and audited.

## License

MIT. See [LICENSE](LICENSE).