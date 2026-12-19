use webapp = "webapp"
use "net"

// A hello-world app built on the standalone Pony web framework.
// Demonstrates: routing, route params, JSON response, static files.
//
// Build:  cd pony-webframework && ./build.sh
// Run:    ./build/hello-world
// Then:   curl http://localhost:3000/
actor Main is webapp.Notify
  let _env: Env

  new create(env: Env) =>
    _env = env
    let app = webapp.App(env, "3000")
      .>get("/", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        h.respond(webapp.StatusOK, "<h1>Hello from the Pony web framework!</h1>")
      } val)
      .>get("/hello/:name", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        let name =
          try h.param("name")?
          else "stranger"
          end
        h.respond(webapp.StatusOK, "Hello, " + name + "!")
      } val)
      .>get("/json", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        let headers: webapp.Headers val =
          recover val
            let hd = webapp.Headers
            hd.set("Content-Type", "application/json")
            hd
          end
        h.respond_with_headers(
          webapp.StatusOK,
          headers,
          "{\"message\":\"hello\",\"framework\":\"pony-webframework\"}")
      } val)
    match app.run(this)
    | let s: webapp.Server tag =>
      env.out.print("Pony web framework hello-world on http://localhost:3000")
    | let err: String =>
      env.err.print("failed: " + err)
      env.exitcode(1)
    end

  be started(port: String) =>
    _env.out.print("listening on :" + port)

  be failed(reason: String) =>
    _env.err.print("server failed: " + reason)
    _env.exitcode(1)
