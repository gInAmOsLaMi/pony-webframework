"""
# aslachotreload

Hot reload for the aSLAC full-stack Pony web framework: a dev server that watches
a directory and auto-refreshes the browser when a watched file changes — the
"edit a file, see it update" feature. Composes hotreload (the inotify file
watcher) with aslacapp (the app scaffold) and aslachobby (the HTTP server).

```pony
use hotreload-server = "hotreload-server"
use "net"

actor Main is aslachotreload.Notify
  new create(env: Env) =>
    let hr = aslachotreload.HotReload(env, "3000", "./public")
    hr.start(this)

  be started(port: String) => None
  be failed(reason: String) => None
```

The dev server serves a page at / that polls /__reload; when a watched file
changes, /__reload returns 1 and the page reloads. This is the shipped
browser-refresh mechanism (polling); LiveView DOM patching is a future
enhancement.

Linux only. No Corral; consume with PONYPATH or `ponyc -p`.
"""

use "net"
use "files"
use webserver = "webserver"
use http = "http"
use hotreload = "hotreload"

// Re-export the Server type so a consumer can match on the result of start()
// without importing aslachobby directly.
type Server is webserver.Server

// Notified of dev-server lifecycle events.
interface tag Notify
  be started(port: String)
  be failed(reason: String)

// The hot-reload dev server: serves a page, watches a directory, and refreshes
// the browser on change. HotReload is a class so its start() can be called
// synchronously and return the Server tag.
class HotReload
  let _env: Env
  let _port: String
  let _dir: String
  let _flag: _ReloadFlag
  var _watcher: (hotreload.Watcher tag | None) = None

  new create(env: Env, port: String, dir: String) =>
    _env = env
    _port = port
    _dir = dir
    _flag = _ReloadFlag.create()

  // Start the dev server and the watcher. Returns the Server tag on success,
  // or a reason string on config failure. ref receiver because it stores the
  // watcher.
  fun ref start(notify: Notify): (webserver.Server tag | String) =>
    let app = webserver.Application

    // The page: HTML with a JS poller that reloads on change.
    let page = _Page.html()
    app.get("/", {(ctx) =>
      let handler = webserver.RequestHandler(consume ctx)
      let headers: http.Headers val =
        recover val
          let h = http.Headers
          h.set("Content-Type", "text/html; charset=utf-8")
          h
        end
      handler.respond_with_headers(http.StatusOK, headers, page)
    } val)

    // /__reload: returns "1" if a change happened since the last poll, "0"
    // otherwise, and resets the flag. The flag actor is captured by the lambda.
    let flag = _flag
    app.get("/__reload", {(ctx) =>
      _ReloadHandler(consume ctx, flag)
    } val)

    let listen_auth = TCPListenAuth(_env.root)
    match app.build()
    | let built: webserver.BuiltApplication =>
      let server = webserver.Server(listen_auth, built, _Notify(notify), "127.0.0.1", _port)
      // Start watching the directory; changes go through the flag.
      let watcher = hotreload.Watcher(_WatchNotify(_flag, _env))
      _watcher = watcher
      watcher.start(_dir)
      server
    | let err: webserver.ConfigError =>
      "route config error: " + err.message
    end

// The reload flag: a tiny actor owning the "changed" bit. The watcher's notify
// sets it; the /__reload handler polls it (and it resets). The safe way to share
// the bit across the watcher actor and the handler actors.
actor _ReloadFlag
  var _changed: Bool = false

  new create() =>
    None

  be mark_changed() =>
    _changed = true

  be poll(reply: _FlagReply) =>
    if _changed then
      _changed = false
      reply.answer("1")
    else
      reply.answer("0")
    end

// The /__reload handler: an async actor that asks the flag and responds.
actor _ReloadHandler is webserver.HandlerReceiver
  embed _handler: webserver.RequestHandler
  let _flag: _ReloadFlag

  new create(ctx: webserver.HandlerContext iso, flag: _ReloadFlag) =>
    _handler = webserver.RequestHandler(consume ctx)
    _flag = flag
    _flag.poll(this)

  be answer(value: String val) =>
    let headers: http.Headers val =
      recover val
        let h = http.Headers
        h.set("Content-Type", "text/plain")
        h
      end
    _handler.respond_with_headers(http.StatusOK, headers, value)

  be dispose() => None
  be throttled() => None
  be unthrottled() => None

// The flag's poll reply: delivered to the handler that asked.
interface tag _FlagReply
  be answer(value: String val)

// The watcher's notify: a WatchNotify actor that marks the flag on change.
actor _WatchNotify is hotreload.WatchNotify
  let _flag: _ReloadFlag
  let _env: Env

  new create(flag: _ReloadFlag, env: Env) =>
    _flag = flag
    _env = env

  be on_change(name: String val, mask: U32) =>
    _env.out.print("change detected: " + name + " - browser will refresh")
    _flag.mark_changed()

// Bridges aslachobby's ServerNotify to aslachotreload's Notify.
actor _Notify is webserver.ServerNotify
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

// The page HTML: a val string constant.
primitive _Page
  fun html(): String val =>
    "<!doctype html>\n<html lang=\"en\">\n<head>\n" +
    "<meta charset=\"utf-8\">\n" +
    "<title>aSLAC hot-reload dev server</title>\n" +
    "<style>body{font-family:system-ui,sans-serif;background:#1e1e2e;color:#cdd6f4;" +
    "display:flex;flex-direction:column;align-items:center;justify-content:center;" +
    "min-height:100vh;margin:0}h1{font-size:1.6rem}.hint{color:#a6adc8;font-size:0.9rem}" +
    "</style>\n</head>\n<body>\n" +
    "<h1>aSLAC hot-reload dev server</h1>\n" +
    "<p class=\"hint\">Edit a file in the watched directory and this page refreshes " +
    "automatically.</p>\n" +
    "<script>\n" +
    "function poll(){fetch('/__reload').then(function(r){return r.text()}).then(function(t){" +
    "if(t==='1'){location.reload()}else{setTimeout(poll,1000)}}).catch(function(){setTimeout(poll,2000)});}\n" +
    "poll();\n" +
    "</script>\n" +
    "</body>\n</html>\n"