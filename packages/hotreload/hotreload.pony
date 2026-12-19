"""
Public API for hotreload: a pure-Pony hot-reload dev server foundation. It watches
a directory for filesystem changes with an inotify-backed watcher and reports them,
so a dev server can rebuild and push the change to the browser automatically — edit
a file, save, and see it update without a manual refresh.

This is the foundation of the full-stack Pony web framework's hot reload (the
"while you edit it I can automatically see what the edits is" feature). The watcher
lives in the _driver subpackage (inotify FFI behind a small C shim); this package
exposes it as a Pony actor. Linux only. No Corral; consumers use PONYPATH or
ponyc -p.
"""

use driver = "_driver"

// A filesystem change the watcher detected: the watch descriptor, the inotify
// event mask, and the affected file name (empty for events with no name).
type FileEvent is driver.FileEvent

// Notified of filesystem changes under a watched directory.
type WatchNotify is driver.WatchNotify

// A directory watcher backed by inotify. Owns one nonblocking inotify instance,
// watches one directory, and reports changes through a WatchNotify as they
// arrive, driven by ASIO readability so it never blocks a scheduler thread.
type Watcher is driver.Watcher