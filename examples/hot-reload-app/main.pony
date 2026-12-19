use webapp = "webapp"
use webui = "webui"
use hotreload = "hotreload"
use "net"
use "files"

// A hot-reload app: serves a page built from templates, watches the templates
// directory, and auto-refreshes the browser when a template changes.
//
// This is the honest Pony hot reload: templates are read at runtime, so editing
// a .html file and reloading the browser shows your change — no recompile needed
// for template edits. (Compiled .pony code changes still need a rebuild; Pony is
// a compiled language and cannot hot-swap native code in a running process.)
//
// How it works:
//   - The home page is re-rendered from the template files on EVERY request, so
//     an edited template shows up on the next load.
//   - A hotreload watcher watches ./templates; on any change it flips a flag.
//   - The page's JS polls /__reload; when a template changed, it reloads.
//
// Build:  cd pony-webframework && ./build.sh hot-reload-app
// Run:    ./build/hot-reload-app/hot-reload-app
// Then:   open http://localhost:3000/, edit templates/home.html, see it refresh.
actor Main is webapp.Notify
  let _env: Env
  let _auth: FileAuth
  let _flag: _ReloadFlag
  let _watcher: hotreload.Watcher

  new create(env: Env) =>
    _env = env
    _auth = FileAuth(env.root)
    _flag = _ReloadFlag.create()
    // Watch the templates directory; changes flip the reload flag. Held as a
    // field so the watcher stays alive for the app's lifetime.
    _watcher = hotreload.Watcher(_WatchNotify(_flag, env))
    _watcher.start("./templates")

    let app = webapp.App(env, "3000")
      // The home page: re-rendered from the templates on every request, so an
      // edited template shows up on the next load. The render function is a
      // standalone (the lambda can only capture fields/params/locals, not
      // methods), so it is referenced by name.
      .>get("/", {(ctx)(auth = _auth) =>
        let h = webapp.RequestHandler(consume ctx)
        let headers: webapp.Headers val =
          recover val
            let hd = webapp.Headers
            hd.set("Content-Type", "text/html; charset=utf-8")
            hd
          end
        // render() returns the page HTML, or an error message string if the
        // templates failed to load. Both are String; serve it as the body.
        h.respond_with_headers(webapp.StatusOK, headers, _PageRender.render(auth))
      } val)
      // /__reload: the browser polls this; returns "1" if a template changed.
      .>get("/__reload", {(ctx)(flag = _flag) =>
        _ReloadHandler(consume ctx, flag)
      } val)

    match app.run(this)
    | let s: webapp.Server tag =>
      env.out.print("hot-reload app on http://localhost:3000")
      env.out.print("watching: ./templates")
      env.out.print("edit templates/home.html and the browser refreshes")
    | let err: String =>
      env.err.print("failed: " + err)
      env.exitcode(1)
    end

  be started(port: String) =>
    _env.out.print("listening on :" + port)

  be failed(reason: String) =>
    _env.err.print("server failed: " + reason)
    _env.exitcode(1)

// Renders the page from the template files. A standalone primitive so the route
// lambda can call it by name (lambdas can only capture fields/params/locals, not
// methods). Called per request so template edits show up without a rebuild.
primitive _PageRender
  fun render(auth: FileAuth): String val =>
    try
      let home = webui.Component.from_file(
        FilePath(auth, "./templates/home.html"))?
        .prop("title", "Hot reload app")
      let page = webui.View.from_file(
        FilePath(auth, "./templates/layout.html"))?
        .prop("title", "Hot reload app")
        .body(home.render()?)
      let html: String val = page.render()?
      html
    else
      "<h1>template error</h1><pre>check templates/home.html and templates/layout.html</pre>"
    end

// The reload flag: a tiny actor owning the "changed" bit.
actor _ReloadFlag
  var _changed: Bool = false
  new create() => None
  be mark_changed() => _changed = true
  be poll(reply: _FlagReply) =>
    if _changed then
      _changed = false
      reply.answer("1")
    else
      reply.answer("0")
    end

interface tag _FlagReply
  be answer(value: String val)

// The /__reload handler: asks the flag and responds.
actor _ReloadHandler is webapp.HandlerReceiver
  embed _handler: webapp.RequestHandler
  let _flag: _ReloadFlag
  new create(ctx: webapp.HandlerContext iso, flag: _ReloadFlag) =>
    _handler = webapp.RequestHandler(consume ctx)
    _flag = flag
    _flag.poll(this)
  be answer(value: String val) =>
    let headers: webapp.Headers val =
      recover val
        let h = webapp.Headers
        h.set("Content-Type", "text/plain")
        h
      end
    _handler.respond_with_headers(webapp.StatusOK, headers, value)
  be dispose() => None
  be throttled() => None
  be unthrottled() => None

// The watcher's notify: marks the flag on a template change.
actor _WatchNotify is hotreload.WatchNotify
  let _flag: _ReloadFlag
  let _env: Env
  new create(flag: _ReloadFlag, env: Env) =>
    _flag = flag
    _env = env
  be on_change(name: String val, mask: U32) =>
    _env.out.print("template changed: " + name + " - browser will refresh")
    _flag.mark_changed()