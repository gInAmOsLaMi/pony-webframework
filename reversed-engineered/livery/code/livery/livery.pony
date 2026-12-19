"""
# Livery (clean re-implementation)

A reverse-engineered, from-scratch re-implementation of `ponylang/livery`: a
LiveView-style, server-rendered reactive UI over WebSocket.

This package mirrors livery's architecture one-for-one so the two can be read
side by side, but it is written from scratch and includes targeted fixes for
issues found during the reverse-engineering pass (see the module-level notes in
each file and `../README.md`). The public surface is intentionally identical:

- `LiveView` / `LiveComponent` traits — the user-facing lifecycle contracts.
- `Socket` / `ComponentSocket` — the handles passed to lifecycle methods.
- `Assigns` — key/value state with change tracking.
- `Router` / `Routes` / `Factory` — path-to-view registration.
- `PubSub` / `InfoReceiver` — server-push plumbing.
- `Listener` / `_Connection` — the WebSocket server actors.
- `PageRenderer` — server-rendered first paint (no socket).
- `_RenderSink` / `_WireProtocol` — the split-render diff engine and JSON wire
  encoding.

## How it works (one connection)

```
browser  --(ws)-->  Listener --accept-->  _Connection actor
                                           | owns: LiveView, Assigns,
                                           |         Socket, _ComponentRegistry,
                                           |         _RenderSink
   on_open:   route lookup -> factory() -> view.mount(socket)
              -> render components -> render -> send render/render_full
   on_text:   decode event -> route to view or component -> maybe re-render
   be info:   external message -> view.handle_info -> maybe re-render
   on_closed: unsubscribe from all PubSub topics
```

State lives only on the server. The browser sends declarative events
(`lv-click`, `lv-change`, `lv-submit`, optionally `lv-target`) and receives
HTML (full or as a split static/dynamic diff) that it patches with morphdom.

## The diff engine, in one paragraph

When a view implements `render_parts` (returning true), the framework drives a
per-connection `_RenderSink` with the template walk. The sink caches the static
segments and the previous dynamic values. On the next render it compares: if the
statics changed, it emits `_FullRender` (statics + all dynamics); if only some
dynamics changed, `_SlotDiff` (index/value pairs); if nothing changed,
`_NoChange` (send nothing). This works only because the `templates` library
collapses every control-flow subtree (`if`/`for`) into a single dynamic slot, so
the number and position of slots is stable across renders for a fixed template.
See `_render_sink.pony`.

## Getting started

1. Implement `LiveView` on a class.
2. Register routes on a `Router`, freeze with `build()`.
3. Create a `PubSub`.
4. Start a `Listener` with the routes and PubSub.

See `../examples/` for working applications and `../test/` for headless checks.
"""