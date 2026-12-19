# hotreload-server

A hot-reload dev server: watch a directory and auto-refresh the browser when a
watched file changes. Built on the `hotreload` inotify watcher and the `webserver`
HTTP server.

## Status

Beta. The shipped browser-refresh mechanism is polling; LiveView-style DOM
patching is a future enhancement.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use hotreload_server = "hotreload-server"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use hotreload_server = "hotreload-server"
use "net"

actor Main is hotreload_server.Notify
  new create(env: Env) =>
    let hr = hotreload_server.HotReload(env, "3000", "./public")
    hr.start(this)

  be started(port: String) => None
  be failed(reason: String) => None
```

The dev server serves a page at `/` with a small script that polls `/__reload`.
When a watched file changes, `/__reload` returns `1` and the page reloads. Run
the `examples/hot-reload-dev` demo to see it work.

Linux only: the watcher uses inotify.