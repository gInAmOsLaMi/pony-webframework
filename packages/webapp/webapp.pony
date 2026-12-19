"""
# aslacapp

The application scaffold for the aSLAC full-stack Pony web framework. An `App`
holds a router (aslachobby.Application), a server config, and a fluent
route-registration API; `run()` starts the HTTP server. This is the "define your
app" entry point — the Laravel/Next.js equivalent — built on aslachobby +
aslacstallion.

```pony
use "webapp"
use "net"

actor Main is aslacapp.Notify
  new create(env: Env) =>
    let app = aslacapp.App(env, "3000")
      .>get("/", {(ctx) => ctx.html("<h1>Hello</h1>")})
      .>get("/users/:id", {(ctx) => ctx.text("user " + ctx.param("id"))})
    app.run(this)

  be started(port: String) => None
  be failed(reason: String) => None
```

Linux only. No Corral; consume with PONYPATH or `ponyc -p`.
"""

use "net"
use "files"
use webserver = "webserver"
use http = "http"

// Re-export the types a consumer needs to write route handlers, so an app does
// not have to import aslachobby and aslacstallion directly. A consumer writes
// `aslacapp.RequestHandler` and `aslacapp.StatusOK` instead of reaching into the
// foundation packages.
type RequestHandler is webserver.RequestHandler
type HandlerContext is webserver.HandlerContext
type HandlerFactory is webserver.HandlerFactory
type HandlerReceiver is webserver.HandlerReceiver
type Status is http.Status
type Headers is http.Headers
type StatusOK is http.StatusOK
type StatusNotFound is http.StatusNotFound
type StatusBadRequest is http.StatusBadRequest
type Server is webserver.Server
type ServerNotify is webserver.ServerNotify

// Notified of app lifecycle events. implementors decide what to do (print the
// URL, log, exit). All behaviors are required so the compiler enforces that a
// new notify handles every event.
interface tag Notify
  // The server is bound and accepting connections on the given port.
  be started(port: String)
  // The server failed to start (port in use, config error, etc.).
  be failed(reason: String)

// The application scaffold. Holds a router (aslachobby.Application) and the
// server config (host, port). Routes are registered with a fluent API
// (.>get, .>post, ...); run() freezes the routes and starts the server.
//
// App is a class (not an actor) so its fluent route methods can chain and its
// run() can be called synchronously from Main.create, returning the Server tag.
class App
  embed _app: webserver.Application
  let _env: Env
  let _host: String
  let _port: String

  // Create an app that will listen on the given port (host defaults to
  // 127.0.0.1). The env supplies the AmbientAuth for the listener and the
  // FileAuth for static file serving.
  new create(env: Env, port: String, host: String = "127.0.0.1") =>
    _app = webserver.Application
    _env = env
    _host = host
    _port = port

  // Register a GET route. The handler is a Hobby HandlerFactory (a val lambda
  // that receives a HandlerContext iso and responds via RequestHandler).
  fun ref get(path: String, factory: webserver.HandlerFactory): App ref =>
    _app.get(path, factory)
    this

  // Register a POST route.
  fun ref post(path: String, factory: webserver.HandlerFactory): App ref =>
    _app.post(path, factory)
    this

  // Register a PUT route.
  fun ref put(path: String, factory: webserver.HandlerFactory): App ref =>
    _app.put(path, factory)
    this

  // Register a DELETE route.
  fun ref delete(path: String, factory: webserver.HandlerFactory): App ref =>
    _app.delete(path, factory)
    this

  // Serve static files from the given directory under the given URL prefix.
  // The prefix must end in /*filepath (Hobby's wildcard convention).
  fun ref static(prefix: String, directory: String): App ref =>
    let root = FilePath(FileAuth(_env.root), directory)
    _app.get(prefix, webserver.ServeFiles(root))
    this

  // Start the server. Returns the Server actor tag on success, or a reason
  // string on config failure. The notify receives started/failed events.
  // ref receiver because build() freezes the route snapshot (it mutates the
  // app's internal state to produce the BuiltApplication).
  fun ref run(notify: Notify): (webserver.Server tag | String) =>
    match _app.build()
    | let built: webserver.BuiltApplication =>
      let auth = TCPListenAuth(_env.root)
      let server = webserver.Server(auth, built, _AppNotify(notify), _host, _port)
      server
    | let err: webserver.ConfigError =>
      "route config error: " + err.message
    end

// Bridges aslachobby's ServerNotify (which has four behaviors) to aslacapp's
// narrower Notify (started/failed). The connection_failed and closed events are
// dropped — an app scaffold does not need per-connection lifecycle.
actor _AppNotify is webserver.ServerNotify
  let _notify: Notify

  new create(notify: Notify) =>
    _notify = notify

  be listening(server: webserver.Server, host: String, service: String) =>
    _notify.started(service)

  be listen_failed(server: webserver.Server, reason: String) =>
    _notify.failed(reason)

  be connection_failed(server: webserver.Server, reason: String) =>
    None

  be closed(server: webserver.Server) =>
    None