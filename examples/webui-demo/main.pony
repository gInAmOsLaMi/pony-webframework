use webapp = "webapp"
use webui = "webui"
use "net"
use "files"

// A webui demo: build a page from reusable components and serve it.
//
// This shows the three pieces of a webui page:
//   1. A Component — a template (card.html) + props (heading, content).
//   2. A View — a layout (layout.html) + a body (the composed components).
//   3. A server — webapp serves the rendered HTML at /.
//
// Build:  cd pony-webframework && ./build.sh webui-demo
// Run:    ./build/webui-demo/webui-demo
// Then:   open http://localhost:3000/
actor Main is webapp.Notify
  let _env: Env
  var _home: (String val | None) = None

  new create(env: Env) =>
    _env = env
    // Build the home page once at startup: two card components composed into
    // the layout. Components are immutable, so this is safe to share.
    try
      let auth = FileAuth(env.root)
      let tpl_dir = "./examples/webui-demo/templates"

      // A card component: the card template + its props.
      let card1 = webui.Component.from_file(
        FilePath(auth, tpl_dir + "/card.html"))?
        .prop("heading", "Pure Pony")
        .prop("content", "Compiled, actor-safe, no garbage-collection pauses.")

      let card2 = webui.Component.from_file(
        FilePath(auth, tpl_dir + "/card.html"))?
        .prop("heading", "Composable")
        .prop("content", "Build a page from reusable components.")

      // The body: the two cards stacked. (In a real app you would compose these
      // into a list; here we concatenate two rendered cards.) Each render()
      // returns an ephemeral String; lift the concatenation to val so it can be
      // passed to body(), which takes a String val.
      let c1: String val = card1.render()?
      let c2: String val = card2.render()?
      let body: String val = c1 + c2

      // The view: the layout + the body + the page title.
      let page = webui.View.from_file(
        FilePath(auth, tpl_dir + "/layout.html"))?
        .prop("title", "Pony webui demo")
        .body(body)

      _home = page.render()?
    else
      env.err.print("failed to build the page")
      env.exitcode(1)
      return
    end

    // Serve the page.
    let home = _home
    let app = webapp.App(env, "3000")
      .>get("/", {(ctx) =>
        let h = webapp.RequestHandler(consume ctx)
        match home
        | let html: String val =>
          let headers: webapp.Headers val =
            recover val
              let hd = webapp.Headers
              hd.set("Content-Type", "text/html; charset=utf-8")
              hd
            end
          h.respond_with_headers(webapp.StatusOK, headers, html)
        | None =>
          h.respond(webapp.StatusNotFound, "page not built")
        end
      } val)

    match app.run(this)
    | let s: webapp.Server tag =>
      env.out.print("webui demo on http://localhost:3000")
    | let err: String =>
      env.err.print("failed: " + err)
      env.exitcode(1)
    end

  be started(port: String) =>
    _env.out.print("listening on :" + port)

  be failed(reason: String) =>
    _env.err.print("server failed: " + reason)
    _env.exitcode(1)