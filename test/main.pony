use webapp = "webapp"
use webui = "webui"
use "net"
use "files"

// test — a Pony web framework app.
//
// Build:  ponyc --debug -Dopenssl_3.0.x -o test . -p /path/to/pony-webframework/packages
// Run:    ./test
// Then:   open http://localhost:3000/
actor Main is webapp.Notify
  let _env: Env

  new create(env: Env) =>
    _env = env
    try
      let auth = FileAuth(env.root)
      // The home page: a component in the layout.
      let home = webui.Component.from_file(
        FilePath(auth, "./templates/home.html"))?
        .prop("title", "test")
      let page = webui.View.from_file(
        FilePath(auth, "./templates/layout.html"))?
        .prop("title", "test")
        .body(home.render()?)
      let html: String val = page.render()?

      let app = webapp.App(env, "3000")
        .>get("/", {(ctx) =>
          let h = webapp.RequestHandler(consume ctx)
          let headers: webapp.Headers val =
            recover val
              let hd = webapp.Headers
              hd.set("Content-Type", "text/html; charset=utf-8")
              hd
            end
          h.respond_with_headers(webapp.StatusOK, headers, html)
        } val)
      app.run(this)
    else
      env.err.print("failed to build the page")
      env.exitcode(1)
    end

  be started(port: String) =>
    _env.out.print("listening on :" + port)

  be failed(reason: String) =>
    _env.err.print("server failed: " + reason)
    _env.exitcode(1)


