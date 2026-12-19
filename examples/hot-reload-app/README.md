# hot-reload-app — hot reload for a real app

A Pony web framework app with hot reload: edit a template and the browser
refreshes automatically, no recompile needed.

## Run it

```sh
cd pony-webframework
./build.sh hot-reload-app
cd examples/hot-reload-app
../../build/hot-reload-app/hot-reload-app
# open http://localhost:3000/, edit templates/home.html, see it refresh
```

## What "hot reload" means here (and what it does not)

Pony is a **compiled** language. When you edit a `.pony` file, you must recompile
(`ponyc`) — there is no way to hot-swap native code in a running process the way
an interpreted language (PHP, Python, JavaScript) can. That is the tradeoff for
Pony's speed and safety.

What **does** work — and what this example shows — is **browser auto-refresh for
templates**. Templates are data, not compiled code:

- The app reads `templates/home.html` and `templates/layout.html` **at runtime**,
  on every request.
- A file watcher (inotify) watches the `templates/` directory.
- When a template changes, the browser's poll of `/__reload` returns `1`, and the
  page reloads — showing your edited template, **with no recompile**.

So: edit a `.html` template → save → the browser refreshes → you see your change.
Edit a `.pony` file → you must rebuild (`./build.sh`) → restart.

## How it works

1. **Per-request rendering.** The `/` route calls `_PageRender.render(auth)`,
   which reads the template files and renders the page on every request. An edited
   template shows up on the next load.
2. **The watcher.** A `hotreload.Watcher` watches `./templates`. On any change it
   flips a `_ReloadFlag` actor.
3. **The poller.** The page's JavaScript polls `/__reload` every second. When the
   flag is set, `/__reload` returns `1` and the page reloads.

## The honest limits

- **Template edits**: instant (edit + refresh, no rebuild). ✅
- **Code edits** (`.pony`): require a rebuild + restart. ❌ (Pony is compiled.)
- **The watcher watches one directory** (`./templates`). To watch more, run more
  watchers.

This is the realistic hot reload for a compiled language: fast feedback for the
templates (the part you edit most during UI work), and a rebuild for the code
(the part that changes less often).