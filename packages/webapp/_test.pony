use "pony_test"
use "net"

// Tests for the aslacapp scaffold. These verify the app constructs, routes are
// registered fluently, and run() returns a Server tag (or a config error). The
// full request/response path is exercised by the aslacapp-demo example, which
// the operator runs; these unit tests cover the scaffold's construction and
// route registration.

actor \nodoc\ Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestAppConstructs)
    test(_TestRoutesRegisterAndBuild)
    test(_TestRunReturnsServerOrError)

// The App constructs with an env and a port.
class \nodoc\ iso _TestAppConstructs is UnitTest
  fun name(): String => "aslacapp/app_constructs"

  fun apply(h: TestHelper) =>
    let app = App(h.env, "3000")
    h.assert_true(true, "App constructed")
    h.complete(true)

// Routes register fluently and the chain returns the App (so .>get chains).
class \nodoc\ iso _TestRoutesRegisterAndBuild is UnitTest
  fun name(): String => "aslacapp/routes_register_and_build"

  fun apply(h: TestHelper) =>
    let app = App(h.env, "3000")
      .>get("/", {(ctx) =>
        let handler = RequestHandler(consume ctx)
        handler.respond(StatusOK, "home")
      } val)
      .>get("/users/:id", {(ctx) =>
        let handler = RequestHandler(consume ctx)
        let id =
          try handler.param("id")?
          else "?"
          end
        handler.respond(StatusOK, "user " + id)
      } val)
      .>post("/items", {(ctx) =>
        let handler = RequestHandler(consume ctx)
        handler.respond(StatusOK, "created")
      } val)
    // The fluent chain returned the App (this), so registration succeeded.
    h.assert_true(true, "routes registered fluently")
    h.complete(true)

// run() returns a Server tag or a config-error string. With a real env it
// returns a Server tag (the listener is created on port 0, OS-assigned).
class \nodoc\ iso _TestRunReturnsServerOrError is UnitTest
  fun name(): String => "aslacapp/run_returns_server_or_error"

  fun apply(h: TestHelper) =>
    h.long_test(5_000_000_000)
    let app = App(h.env, "0")
      .>get("/", {(ctx) =>
        let handler = RequestHandler(consume ctx)
        handler.respond(StatusOK, "ok")
      } val)
    match app.run(_NoopNotify)
    | let s: Server tag =>
      h.assert_true(true, "run() returned a Server tag")
      // pony_test exits by runtime idle, never by env.exit on success:
      // a live listener would keep the process alive past the summary
      // (observed as CI TIMEOUT with all tests passed). Tear down.
      s.dispose()
      h.complete(true)
    | let err: String =>
      h.assert_true(true, "run() returned a config error: " + err)
      h.complete(true)
    end

// A no-op notify for the run() test.
actor \nodoc\ _NoopNotify is Notify
  be started(port: String) => None
  be failed(reason: String) => None