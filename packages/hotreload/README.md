# hotreload

An inotify-based file watcher for Pony: watch a directory for filesystem changes
(create, modify, delete, move) and get notified as they happen.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use hotreload = "hotreload"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use hotreload = "hotreload"

actor Main
  new create(env: Env) =>
    let watcher = hotreload.Watcher(_Notify)
    watcher.start("./src")

actor _Notify is hotreload.WatchNotify
  be on_change(name: String val, mask: U32) =>
    // a file under the watched directory changed
    None
```

The watcher owns one nonblocking inotify instance and watches one directory. It
is driven by ASIO readability, so it never blocks a scheduler thread. Watch
several directories by running several watchers.

Linux only: inotify is a Linux kernel interface. The `hotreload-server` package
builds a hot-reload dev server on top of this one.