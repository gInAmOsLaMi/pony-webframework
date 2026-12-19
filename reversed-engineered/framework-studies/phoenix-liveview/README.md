# Phoenix LiveView: Architecture, Design Patterns, and Lessons for a Pony Web Framework

## Overview

Phoenix LiveView is a server-driven, stateful live view layer for Elixir/Phoenix web applications. It renders HTML on the server, keeps that HTML stateful in a process, sends fine-grained DOM diffs over a WebSocket, and lets the client morph the DOM in place. It is the most mature and widely deployed implementation of this pattern: server-owned UI state, no bespoke client-side app code for interactivity.

This study examines LiveView's actual source code (v1.0.17, cloned from GitHub) and API docs (v1.2.18 on hexdocs.pm), then compares the architecture against livery — Pony's LiveView-style reactive UI library at `/home/pony/aslacradio/ponylang/livery/`. The goal is not to copy Phoenix, but to extract the design wisdom behind its decisions and see which apply to Pony and livery.

**Sources studied:**
- `phoenix_live_view` v1.0.17 source (`/tmp/opencode/phoenix_live_view/`): `lib/phoenix_live_view/channel.ex` (1661 lines), `socket.ex`, `diff.ex`, `lifecycle.ex`, `async.ex`, `live_stream.ex`, `router.ex`, `plug.ex`, `static.ex`, `controller.ex`, `test/client_proxy.ex`, `test/dom.ex`, `assets/js/phoenix_live_view/` (`dom_patch.js`, `live_socket.js`, `view.js`)
- hexdocs.pm v1.2.18: `Phoenix.LiveView` behaviour docs, guides (welcome, live-navigation, bindings)
- livery source: `live_view.pony`, `socket.pony`, `_connection.pony`, `_render_sink.pony`, `_wire_protocol.pony`, and the reverse-engineering artifacts in `reversed-engineered/livery/README.md` and `SUMMARY.md`

**Version honesty note:** the source clone is v1.0.17; the docs read are v1.2.18. Between those versions, some APIs were added (e.g. `stream_configure` variants, `handle_async` refinements, `stream` at the component level). Where behavior differs between versions, this study says so.

---

## 1. The Server-Driven Reactive UI Model

### 1.1 The core bet

LiveView's fundamental premise: **the server owns the UI state, and the client is a dumb renderer**. There is no client-side "app" with its own state model. The server is the single source of truth; the browser applies changes the server describes.

This is the opposite of React's model, where the client is a state machine and the server is (at most) a state hydrator. LiveView's model works because of three properties of web apps:

1. **The HTML document is not precious.** It is generated output, not a state machine. If the server can render it once, it can render it again and describe the difference.
2. **Network latency is the enemy of perceived performance.** Every client-side state update that needs server data costs a round trip. If the server already has the state, there is no round trip — the diff comes back in one hop.
3. **The complexity budget is better spent in one language.** One codebase (Elixir) holds the entire app: state, logic, rendering. No TypeScript/JavaScript state layer to keep in sync.

### 1.2 The dual-render guarantee

LiveView guarantees a regular HTML page even with JavaScript disabled. This is not an accident or a fallback mode — it is structural:

- A LiveView route starts as a **regular HTTP request** (`lib/phoenix_live_view/plug.ex` → `Phoenix.LiveView.Router.live/4` expands to `Phoenix.Router.get(path, Phoenix.LiveView.Plug, action, opts)`).
- The `Plug`/`Controller` renders the LiveView **disconnected**: no server process is spawned. The `mount/3` callback runs once in the disconnected path, with `socket.connected? == false`. The rendered HTML is a complete page served by the normal HTTP stack (`lib/phoenix_live_view/static.ex`, `controller.ex`).
- Only when the client's JavaScript connects does a **stateful process** get spawned, and `mount/3` runs a second time — this time with the connection context.

This "mount runs twice" design is the single most distinctive aspect of LiveView's lifecycle. It means:

- Your `mount/3` code must be safe to run without a connection. Common mistake: querying the database in `mount/3` is fine twice, but opening a PubSub subscription in `mount/3` without checking `connected?` leaks subscriptions on the disconnected render.
- The disconnected render is the **progressive enhancement baseline**: crawlers, no-JS browsers, and slow devices get a real page.
- Static rendering (`Phoenix.LiveView.Static`) extends this: a whole page of LiveViews can be rendered to static HTML once, served from a cache, with each browser upgrading independently on connect.

### 1.3 The socket as the unit of state

Everything about a LiveView lives in `Phoenix.LiveView.Socket` (`lib/phoenix_live_view/socket.ex`). It is a struct containing:

- `assigns` — the user's state, a map of keys to values
- `private` — framework state, including `live_temp` (the ephemeral storage for async results and stream entries), `fingerprints`, `redirected`, `transport_pid`, `sticky?`
- `transport_pid` — the process (GenServer Channel) that owns the connection
- `id`, `view`, `topic`, `joined?`, `flash`, etc.

The `assign/3` function is the heart of the model. It does three things:

1. Sets the value in `assigns`.
2. **Marks the key as changed** in `assigns.__changed__` (a set/map of dirty keys).
3. If called during render, throws into the template engine to trigger a re-render.

Change tracking is **per-key, not per-value**. `assign(socket, :count, count + 1)` dirties `:count`; a re-render happens only because `:count` is dirty. Phoenix does *not* diff old vs. new values — it trusts the developer's signal. The client then gets a diff computed from the rendered output, not from the state.

> **Pony comparison:** livery's `Assigns` type does the same thing — a keyed store with a change-tracking map. The Phoenix `assign` marks dirty keys; livery's `assign`/`assign_new` do the equivalent. Both are "developer says what changed, framework re-renders" models rather than deep-comparison models. This is the correct choice for both: deep comparison is expensive and fragile for arbitrary user data.

---

## 2. WebSocket Transport: Phoenix Channels

### 2.1 The channel layer

LiveView does not talk raw WebSocket. It rides on **Phoenix Channels** (`lib/phoenix/channel.ex`), a higher-level abstraction:

- A channel is a **bidirectional, message-based** protocol over a single WebSocket connection.
- Each channel is identified by a **topic** (a string like `"lv:0x123..."` — one topic per LiveView mount).
- Messages are **JSON objects** with `topic`, `event`, `payload`, and `ref` fields.
- Every message can have a **ref** (a unique id) for request/reply correlation.
- Channels are managed by **Phoenix.Socket** (the transport) and a **Channel server** (the GenServer that IS the LiveView).

The key insight: **LiveView is one GenServer per connected view**, and the transport is a separate GenServer per WebSocket connection. A single WebSocket can carry many LiveViews (many topics), because the Channel layer multiplexes.

### 2.2 The channel.ex GenServer

`lib/phoenix_live_view/channel.ex` is the file that defines the actual LiveView process. It is a `Phoenix.Channel` (and thus a GenServer) with these responsibilities:

- **`init/1`**: verifies the signed session token, replies `"stale"` or `"unauthorized"` if invalid, otherwise starts the user's LiveView module via `mount/3`.
- **`handle_info/2`**: the central dispatch. Messages include:
  - `%Phoenix.Channel.Event{event: "live_redirect" | ...}` — client events
  - `{:live_patch, ...}` — URL patch from client
  - `{:cids_destroyed, ...}` — component cleanup
  - `{:progress, ...}` — upload progress
  - `{:allow_upload, ...}` — upload approval
  - `{:async_result, ...}` — async task completion
  - `{:send_update, ...}` — push_event-style updates
  - `:redirect` — redirect request
- **`handle_changed/2`** → **`maybe_diff/2`** → **`render_diff/2`** → **`push_diff/3`**: the render pipeline. If `Utils.changed?(socket)` is false, it skips re-render entirely.
- **`handle_cast/2`**: handles `:diff`, `:event`, `:join_ref`, etc.

Notable design details:

- **`hibernate_after: 15000`** — the GenServer is configured to hibernate (release its heap) after 15 seconds of idle time. A LiveView that does nothing costs almost no memory. This is the process-model answer to "how do you scale 10,000 concurrent LiveViews on one machine": each is a tiny, mostly-hibernating process.
- **Process monitoring of transport and parent** — the Channel monitors the transport pid and its parent supervisor, so if either dies, the LiveView terminates cleanly (via `terminate/2`).
- **`check_patch_redirect_limit!`** — guards against infinite redirect loops (limit 20).

### 2.3 The client side: live_socket.js and view.js

`assets/js/phoenix_live_view/live_socket.js` defines the `LiveSocket` class with options:

- `maxReloads` — how many full-page reloads before giving up (prevents infinite reconnect loops)
- `failsafeJitter`, `reloadJitter` — randomization to avoid reconnect storms
- `loaderTimeout` — how long before showing a "reloading" indicator
- `disconnectedTimeout` — when to consider the connection truly dead
- `params` — a function re-evaluated on every reconnect (so tokens are refreshed)
- `metadata` — per-event metadata callback

The `View` class (`assets/js/phoenix_live_view/view.js`) manages the join lifecycle: `join`, `onJoin`, `onJoinComplete`, channel push with ref-based replies, and destroy hooks. The client sends events via `channel.push("event", payload)` and gets refs back for correlation.

### 2.4 Reconnect semantics

When the connection drops and reconnects, the client does **not** resume the old state. It performs a **fresh mount** with a `_mounts` counter in the connect params. This is a deliberate design choice:

- No complex state-sync protocol between old and new process.
- The server-side state is whatever it is; the fresh mount re-derives it.
- The client re-renders the full page from the new mount's render.

This is the "stateless reconnect" model. It is simpler and more robust than trying to replay a diff log, at the cost of losing in-flight ephemeral state (live_temp). Phoenix accepts this tradeoff deliberately — the docs explicitly warn that `live_temp` (async results, stream entries) is lost on reconnect.

---

## 3. DOM Patching: Server-Side Diff + Client-Side Morphdom

### 3.1 The server computes the diff

`lib/phoenix_live_view/diff.ex` implements the server-side diff engine. The core data structure is the `Diff` struct with three maps:

- `@static :s` — static content (HTML chunks that don't change between renders), keyed by fingerprint
- `@dynamics :d` — dynamic content (values that change), keyed by position
- `@components :c` — component render results, tracked by cid

The fingerprinting system works like this: during render, each template region is fingerprinted. If a region's fingerprint matches the previous render, it goes into `:s` (static, shared across renders). If it differs, it goes into `:d` (dynamic). The diff sent to the client is then a compact description: "replace dynamic region N with this new HTML; static regions unchanged."

This is the crucial optimization: **most of a page doesn't change between renders**. By fingerprinting and sharing static regions, the diff payload is small even for large pages. The `to_iodata` function serializes the diff to the wire format (JSON-ish iodata).

### 3.2 The client morphs with dom_patch.js

`assets/js/phoenix_live_view/dom_patch.js` is a fork of `morphdom` (the MIT-licensed DOM morphing library by Patrick Ketaille) with LiveView-specific extensions. Key features:

- **`getNodeKey`** — identifies nodes by `id` or `data-phx-magic-id` (a hidden attribute LiveView injects for stable node identity)
- **`childrenOnly`** — for `phx-update="append"`/`"prepend"`/`"replace"`, only manipulate children
- **Stream positioning** — when a stream inserts a node, it's positioned via `PHX_STREAM_REF` so the client knows where it belongs
- **Focused-input preservation** — if the user is typing in an input, morphdom skips re-rendering that input's value (the `focusedInput` tracking). This is essential: without it, every re-render would clobber the user's cursor.
- **`phx-ignore`** — nodes marked `phx-ignore` are never touched by morphdom (for third-party widgets that own their DOM)
- **Sticky elements** — elements with `data-phx-sticky` are preserved across morphs (for things like video players)
- **`PHX_REF_LOCK`** — optimistic ref locking: if the client has already applied an update with a given ref, it won't re-apply it
- **`phx-remove`** — pending removes are tracked so elements are removed in the right order (prevents flash-of-wrong-content)

### 3.3 Why morphdom and not a virtual DOM

LiveView deliberately chose **server-computed HTML diffs + client-side morphdom** over a virtual DOM reconciliation. The reasoning:

1. **The server already has the full HTML.** It rendered it. Computing the diff is a string/AST comparison, not a tree-walk of a virtual DOM.
2. **The client doesn't need to understand the app.** Morphdom is a generic DOM operation: "make the actual DOM look like this target HTML." No app-specific reconciliation logic.
3. **Smaller payloads.** The static/dynamic fingerprinting means unchanged regions cost zero bytes. A virtual DOM would still need to serialize the full tree.

The tradeoff: morphdom operates on raw HTML strings, so it can't do the fine-grained "this component re-rendered, so only update its subtree" optimization that React's vDOM gives. LiveView compensates with component-level cids (see §4) and streams (see §8).

> **Honesty note:** the morphdom fork internals (the actual node-by-node morph algorithm) were not studied in depth. The features above are what LiveView's integration layer adds on top of morphdom; the underlying morph algorithm is morphdom's own.

---

## 4. The Component Model

### 4.1 Function components and LiveComponent

Phoenix has two component flavors:

- **Function components** — plain functions that return a render tree. They are inlined into the parent's render; no separate process, no separate state. They receive assigns and return HTML.
- **LiveComponent** (`Phoenix.LiveComponent`) — a stateful component with its own `mount`, `update`, `handle_event`, `render`. Each LiveComponent instance is tracked by a **cid** (component id) and can be targeted independently.

LiveComponents are the key to the "component-level diff" optimization. When a LiveComponent's `update/1` runs, its render result is diffed **separately** from the parent. The diff for a component carries its cid, so the client can apply just that component's subtree update without touching the parent.

### 4.2 Component targeting and events

Events from a component can be sent with `phx-target="#component-id"` or via `send_update/2,3`. The `send_update` function pushes an update to a specific component (or all instances of a component type) without a full re-render. This is LiveView's equivalent of "call a method on a child component."

The component lifecycle:
1. `mount/1` — when the component is first rendered
2. `update/1` — called on every re-render where the component's assigns changed
3. `handle_event/3` — for events targeting this component
4. `render/1` — produces the component's HTML
5. `cids_destroyed` — cleanup when the component is removed

### 4.3 The cid system

Components are tracked by `cid` (an integer). The `Diff` struct's `:c` map holds component render results keyed by cid. On the client, `data-phx-component` attributes mark component roots, and morphdom uses these to scope updates.

> **Pony comparison:** livery has a `LiveComponent` trait with a `_ComponentRegistry` that tracks live component instances with a **256-instance limit** per connection. This is a hard cap where Phoenix has none (Phoenix components are limited only by memory). The registry approach means livery components are identified by registry slot rather than by a server-assigned cid. Both systems solve the same problem — "how do I address a component instance for targeted updates" — with different mechanisms.

---

## 5. Event Handling

### 5.1 Event flow

Client events originate from DOM bindings (`phx-click`, `phx-change`, `phx-submit`, etc. — see `assets/js/phoenix_live_view/dom.js` for the binding system). The flow:

1. Client JS detects the event, extracts `phx-value-*` attributes as a payload.
2. Sends via `channel.push("event", %{"event" => event_name, "value" => payload})` over the WebSocket.
3. Server receives `%Phoenix.Channel.Event{event: "event", payload: ...}` in `handle_info`.
4. `Channel` dispatches to the user's `handle_event/3` callback.
5. If `handle_event` assigns change, the render pipeline fires (see §1.3, §3.1).

### 5.2 The binding system

Bindings are declarative DOM attributes:

- `phx-click="my_event"` — fires on click
- `phx-change="my_event"` — fires on form change (with debounce)
- `phx-submit="my_event"` — fires on form submit
- `phx-value-key="val"` — attaches data to the event payload
- `phx-debounce="300"` — debounces the event (ms or `true` for default)
- `phx-throttle="300"` — throttles the event
- `phx-window-keydown`, `phx-window-keyup`, etc. — window-level events
- `phx-hook="MyHook"` — attaches a JS hook for imperative DOM control
- `phx-update="append|prepend|replace|ignore"` — controls how morphdom updates the bound element

### 5.3 Security: never trust the payload

The docs are emphatic: **event payloads come from the client and must be validated**. The `handle_event` callback receives whatever the client sent. Phoenix's stance is that the server is the authority; client payloads are untrusted input, like any HTTP parameter.

This is a subtle but important design point. The `phx-value-*` system makes it *easy* to send data from client to server, which is also how it's easy to send *bad* data. The framework provides no automatic validation — that's the developer's job.

### 5.4 The hooks system (lifecycle.ex)

`lib/phoenix_live_view/lifecycle.ex` implements a **hook pipeline** that wraps every lifecycle stage:

- Stages: `mount`, `handle_params`, `handle_event`, `handle_info`, `handle_async`, `after_render`
- `attach_hook/4` and `detach_hook/3` register hooks at a stage
- Hooks are reductions: they receive `(stage, params, socket)` and return `{:cont, socket}` or `{:halt, socket}`
- `on_mount` hooks run at mount time and can halt the mount (e.g., for auth guards)

This is LiveView's middleware system. It's how you implement "check auth before every event," "log every render," "halt on validation failure," etc. The `{:cont}/{:halt}` reduction pattern is clean: a hook either passes the socket along or stops the pipeline.

> **Pony comparison:** livery has no equivalent of this hook/middleware pipeline. Livery's `handle_event` is a direct method on the `LiveView` trait. Adding a hook system to Pony would require either (a) a pipeline of function references stored in the actor, or (b) a trait-based approach where the framework calls through a chain. The `{:cont}/{:halt}` reduction maps well to Pony's `recover`/`consume` patterns, but it's a feature livery doesn't have yet.

---

## 6. State Management

### 6.1 Assigns as the state container

All user state lives in `socket.assigns`. The rules:

- `assign(socket, key, value)` — set a key, mark it dirty
- `assign_new(socket, key, fun)` — set only if not already present (lazy init)
- `update(socket, key, fun)` — set a key via a function of its current value
- `delete_assign(socket, key)` — remove a key
- `assign(socket, :__changed__, ...)` — the dirty-key tracking map

Change tracking is **explicit**: the developer calls `assign` and the framework trusts it. There is no automatic "did this value actually change" check. If you assign the same value, the framework still considers it changed (unless you guard with `assign_new` or a manual check).

### 6.2 The live_temp ephemeral store

`socket.private.live_temp` is an ephemeral key-value store for data that should NOT survive a reconnect:

- Async task results (`assign_async` stores results here)
- Stream entries (the `LiveStream` data lives here)
- Upload progress

The docs explicitly warn: `live_temp` is lost on reconnect. This is the "stateless reconnect" tradeoff (§2.4). If you need durable state, use `assigns` (which survive because the process re-mounts and re-derives them) or an external store (ETS, database, PubSub).

### 6.3 PubSub for distributed state

For multi-node Phoenix apps, LiveView uses **Phoenix PubSub** to broadcast state changes across nodes. The pattern:

1. A LiveView (or any process) publishes a message to a PubSub topic.
2. Other LiveViews subscribed to that topic receive the message via `handle_info`.
3. They update their assigns and re-render.

This is how you build "chat room" or "collaborative editor" apps: the state lives in the database or an ETS table, PubSub broadcasts changes, and each LiveView process re-renders on receipt.

> **Pony comparison:** livery has a `PubSub` abstraction and a `subscribe`/`unsubscribe` API on `Socket`. The architecture is the same: one actor per connection, PubSub for cross-connection broadcast. The Pony version is arguably cleaner because actor message passing is the native primitive — PubSub is just "send a message to N actors."

### 6.4 The redirect and flash system

`redirect(socket, to, opts)` sets `socket.private.redirected` and the channel process handles the redirect on next render. `put_flash(socket, key, value)` stores a one-time message that survives a redirect (via session/cookie). These are the "navigation side effects" — they don't change the current render directly but affect the next one.

---

## 7. Routing and Navigation

### 7.1 The router macros

`lib/phoenix_live_view/router.ex` defines the routing macros:

- `live "/path", PageView, :action` — expands to `Phoenix.Router.get("/path", Phoenix.LiveView.Plug, action: :action)`
- `live_session ":app", opts do ... end` — scopes LiveViews under a session (shared layout, on_mount hooks)
- `live "/path/:id", PageView, :show` — path parameters become assigns
- Actions map to `@live_action` assign — the `handle_params` callback receives the action

The `live` macro is just sugar over `Phoenix.Router.get` with the `Phoenix.LiveView.Plug`. This means LiveView routes are regular Phoenix routes — they go through the same pipeline, plugs, and middleware.

### 7.2 Navigation: patch vs navigate vs href

LiveView has three navigation mechanisms with distinct semantics (documented in `guides/live-navigation.md`):

- **`push_patch(socket, to: "/path", replace?: true)`** — changes the URL without a full page reload. Triggers `handle_params` on the current LiveView. Use for "filter changed, update the list" within the same view.
- **`push_navigate(socket, to: "/path")`** — full page reload. Tears down the current LiveView, starts a new one. Use for "go to a different page."
- **`href="/path"`** — a regular link. Behaves like `push_navigate` when clicked (the client intercepts and does a navigate).

The distinction matters because `push_patch` preserves the LiveView process (and its state), while `push_navigate` creates a new one. `handle_params` is the callback that fires on patch — it's where you parse the new params and update state.

### 7.3 The handle_params callback

`handle_params(params, uri, socket)` fires:
- On initial mount (after `mount/3`)
- On every `push_patch`
- On `live_redirect` / `live_patch` from the client

It receives the parsed params (path params, query params) and the action. This is the "URL as state" callback — the place where you sync the URL to your assigns.

---

## 8. Streams and Async

### 8.1 LiveStream: incremental list updates

`lib/phoenix_live_view/live_stream.ex` implements the `LiveStream` struct for efficiently updating large lists. The problem it solves: if you have a list of 10,000 items and one item changes, a full re-render sends the whole list. Streams let you send only the changed item.

The `LiveStream` struct has:
- `inserts` — a map of dom_id → rendered HTML for new items
- `deletes` — a set of dom_ids to remove
- `reset?` — whether to reset the whole stream (clear and re-render)
- `dom_id` function — how to compute a stable id for each item

The `Enumerable` impl requires **direct for-comprehension consumption** (`for item <- stream do ... end`), not `Enum` functions. This is because the stream needs to track which items were consumed for the diff.

On the client, stream entries are positioned via `PHX_STREAM_REF` (see §3.2), and `phx-update="stream"` on the container tells morphdom to use stream semantics (append/prepend/replace individual items).

### 8.2 Async: assign_async and start_async

`lib/phoenix_live_view/async.ex` implements async task execution:

- `assign_async(socket, key, fun)` — spawns a linked task, monitors it, stores the result in `live_temp` under `key`. When the task completes, the result is delivered as a message to the LiveView process, which triggers a re-render with the result available via `socket.assigns[key]`.
- `start_async(socket, key, fun)` — same but returns a `Task` you can `cancel_async` on.
- `cancel_async(socket, key)` — cancels a running task.

The `AsyncResult` struct has `ok?`, `loading?`, `failed?`, and `result` fields. The template can pattern-match on these to show loading states.

Key implementation detail: async tasks are **linked** to the LiveView process and **monitored** with `:erlang.monitor`. If the task crashes, the LiveView gets an `{:EXIT, ...}` message. If the LiveView dies, the task is killed (link). The docs warn against capturing the whole socket in the async function (it would retain the entire process state in the task's closure).

### 8.3 The async result flow

1. `assign_async(socket, :user, fn -> fetch_user() end)` — spawns task, marks `:user` as loading
2. Re-render happens immediately (with `loading?` state)
3. Task completes, sends `{:async_result, ref, result}` to the LiveView process
4. `handle_info` receives it, stores result in `live_temp`, marks `:user` as changed
5. Re-render with the actual data

This is the "optimistic render then reconcile" pattern — render the loading state first, fill in data when it arrives.

---

## 9. Testing

### 9.1 The client_proxy architecture

`lib/phoenix_live_view/test/client_proxy.ex` is the test harness. It's a GenServer that:

1. Starts **real Channel processes** (real LiveView GenServers) under a test supervisor.
2. Sends `Phoenix.Channel` messages directly, **bypassing the transport** (no WebSocket, no browser).
3. Maintains a **parsed HTML state** via Floki (the HTML parser library).
4. Applies server diffs to this HTML state using `DOM.merge_diff` (which mirrors the client's `dom_patch.js` behavior).
5. Provides `render_click`, `render_submit`, `render_change`, etc. — these send events directly to the LV process.

This is a brilliant design: **the test harness runs the real server code, not a mock**. The only thing it doesn't run is the actual browser. The `DOM.merge_diff` function in `test/dom.ex` reimplements the client-side morphdom logic in Elixir using Floki, so the test sees the same HTML the browser would see.

### 9.2 The test workflow

```elixir
{:ok, socket} = conn(:post, "/live") |> LiveViewTest.socket(FakeUserSocket)
{:ok, view, html} = live(conn, "/my-live-view")
assert html =~ "Hello"

view |> element("#my-button") |> render_click()
assert render(view) =~ "Clicked"
```

The `live/2` function connects a test socket, mounts the LiveView, and returns a `Phoenix.LiveViewTest` proxy. Events are sent via `render_click`/`render_submit`/etc. The test asserts on the rendered HTML.

### 9.3 What this tests and what it doesn't

**Tests:**
- Server-side logic (mount, handle_event, render, async, streams)
- The diff computation (server side)
- The DOM merge (via `DOM.merge_diff`, a reimplementation of client behavior)

**Doesn't test:**
- The actual browser morphdom (the JS)
- CSS, layout, visual rendering
- Real WebSocket transport

This is the standard tradeoff for server-driven UI testing: you can test the server thoroughly without a browser, but you can't test the client's DOM manipulation without a browser. Phoenix accepts this — the JS is "generic morphdom" and assumed correct.

---

## 10. Livery Comparison

### 10.1 Architectural similarity

Livery and Phoenix LiveView are strikingly similar at the architectural level:

| Aspect | Phoenix LiveView | Livery |
|--------|-----------------|--------|
| Process model | One GenServer per LiveView | One actor per connection |
| State container | `Socket.assigns` with `__changed__` | `Assigns` with change tracking |
| Transport | Phoenix Channels (JSON over WebSocket) | `_WireProtocol` (JSON over WebSocket) |
| Rendering | Server renders HTML, diffs, client morphdoms | Server renders, sends via `_RenderSink` split rendering |
| Components | LiveComponent with cid tracking | `LiveComponent` trait with `_ComponentRegistry` |
| Async | `assign_async`/`start_async` with linked tasks | (not yet implemented in livery) |
| PubSub | Phoenix PubSub | `PubSub` abstraction |
| First paint | Disconnected static render | `PageRenderer` for HTTP first paint |
| Reconnect | Fresh mount with `_mounts` counter | (livery's reconnect behavior not fully documented) |

The core insight both share: **one actor/process per connection, server-owned state, JSON wire protocol, change-tracked assigns**. This is the server-driven reactive UI pattern, independently arrived at in two languages.

### 10.2 What Phoenix does better

**1. The diff engine.** Phoenix's fingerprinting + static/dynamic split (§3.1) is a sophisticated optimization livery doesn't have. Livery sends rendered HTML; Phoenix sends a *diff* of rendered HTML. For large pages with small changes, this is a massive bandwidth win.

**2. The hook/middleware pipeline.** Phoenix's `attach_hook`/`on_mount` system (§5.4) provides a clean way to add cross-cutting concerns (auth, logging, validation). Livery's `handle_event` is a direct method with no interception point.

**3. Streams.** Phoenix's `LiveStream` (§8.1) solves the "large list update" problem elegantly. Livery has no equivalent — it would re-render the whole list.

**4. Async tasks.** Phoenix's `assign_async`/`start_async` (§8.2) with the `AsyncResult` loading-state pattern is a complete solution. Livery doesn't have this yet.

**5. The test harness.** Phoenix's `client_proxy` (§9.1) runs real server code and reimplements client DOM behavior in Elixir. This is a level of test fidelity livery doesn't have (Pony has no equivalent of Floki for HTML parsing in the test harness).

**6. Reconnect semantics.** Phoenix's "fresh mount on reconnect" (§2.4) is a deliberate, documented, robust design. Livery's reconnect behavior is less clearly specified.

### 10.3 What livery does well

**1. Pony's type system.** Livery's `LiveView` and `LiveComponent` traits are checked at compile time. Phoenix's callbacks are dynamic (Elixir has no compile-time contract for `handle_event/3`). A missing callback in Phoenix is a runtime error; in Pony, it's a compile error.

**2. Actor isolation.** Pony's actor model gives livery's per-connection actors stronger guarantees than Elixir's GenServers. No shared mutable state between connections, ever. The `Assigns` change tracking is safe by construction.

**3. The _RenderSink split rendering.** Livery's `_RenderSink` separates the render phase from the commit phase with a transaction lifecycle. This is a cleaner separation of concerns than Phoenix's "render directly into the socket" model.

**4. The _NullInfoReceiver Null Object.** Livery uses a Null Object pattern (`_NullInfoReceiver`) for the info receiver, which is a clean Pony idiom. Phoenix has no equivalent — it just uses `handle_info` directly.

**5. The 256-component limit as a design choice.** Livery's `_ComponentRegistry` with a 256-instance limit is an explicit resource bound. Phoenix has no such limit (components are limited only by memory). The limit is a feature: it forces developers to think about component lifecycle and prevents unbounded growth.

### 10.4 What livery should adopt from Phoenix

**1. A diff engine.** This is the highest-value adoption. Livery should implement server-side fingerprinting and static/dynamic diff splitting. Even a simpler version (hash each rendered region, send only changed regions) would dramatically reduce bandwidth for pages with small changes.

**2. A hook/middleware pipeline.** Livery should add an `attach_hook`/`on_mount` system. The `{:cont}/{:halt}` reduction pattern maps directly to Pony's `recover`/`consume`. This would enable auth guards, logging, and validation without touching every `handle_event`.

**3. Async tasks.** Livery should implement `assign_async`/`start_async` with linked tasks and monitors. Pony's `Actor.spawn` + `monitor` + message passing maps directly to Phoenix's `assign_async` pattern. The `AsyncResult` loading-state struct is a clean API.

**4. Streams.** Livery should implement a `LiveStream` equivalent for efficient large-list updates. The `Enumerable`-with-direct-consumption requirement is awkward in Pony, but the core idea (track inserts/deletes by dom_id, send only changes) is sound.

**5. A test harness.** Livery should build a `client_proxy` equivalent: a test harness that runs real LiveView actors, sends events directly (bypassing the transport), and maintains an HTML state for assertions. Pony would need an HTML parser library (or a simpler DOM representation) for this.

**6. Documented reconnect semantics.** Livery should explicitly document and implement the "fresh mount on reconnect" model, with the `_mounts` counter and the `live_temp` loss warning.

### 10.5 What Phoenix should learn from livery (for completeness)

This is a one-way study, but for symmetry: Phoenix's GenServer model is less safe than Pony's actor model. Phoenix's dynamic callbacks are less safe than Pony's trait system. Phoenix's unbounded component registry is less safe than livery's 256 limit. These are the tradeoffs of a dynamically-typed language vs. a statically-typed one with compile-time contracts.

---

## Summary

### What was learned

Phoenix LiveView is the most complete implementation of the server-driven reactive UI pattern. Its architecture is: one GenServer per connected view, change-tracked assigns as the state container, server-computed HTML diffs (with fingerprinting and static/dynamic splitting) sent over Phoenix Channels, client-side morphdom for DOM patching, and a hook/middleware pipeline for cross-cutting concerns. The "mount runs twice" design (disconnected static render + connected stateful render) guarantees progressive enhancement. Reconnect is a fresh mount, not a state resume. The test harness runs real server code and reimplements client DOM behavior in Elixir.

The core pattern — server-owned state, server-rendered HTML, server-computed diffs, client-side morphing — is language-agnostic and maps directly to Pony's actor model. Livery has independently arrived at the same architecture. The differences are in the optimizations Phoenix has accumulated: the diff engine, the hook pipeline, streams, async tasks, and the test harness.

### 3-5 most important design lessons

**1. Change tracking must be explicit, not automatic.** Phoenix's `assign` marks keys dirty; the framework trusts the developer's signal. Deep-comparing values is expensive and fragile. Livery does the same with its `Assigns` change-tracking map. This is the correct design for both.

**2. The diff is the unit of transfer, not the state.** Phoenix doesn't send "the new state" — it sends "the diff between the old render and the new render." The fingerprinting system makes this efficient. This is the key optimization for bandwidth, and livery should adopt it.

**3. Reconnect should be a fresh mount, not a state resume.** Phoenix's "stateless reconnect" model (fresh mount with `_mounts` counter, `live_temp` lost) is simpler and more robust than trying to replay a diff log. The tradeoff (losing ephemeral state) is acceptable because durable state lives in assigns or external stores.

**4. The hook pipeline is the right abstraction for cross-cutting concerns.** Phoenix's `attach_hook`/`on_mount` with `{:cont}/{:halt}` reductions cleanly separates "what happens on every event" from "what this specific view does." Livery lacks this and should add it.

**5. Test the server, not the browser.** Phoenix's `client_proxy` harness runs real LiveView processes and reimplements client DOM behavior in Elixir. This tests the server thoroughly without a browser. The client JS is "generic morphdom" and assumed correct. This is the right tradeoff for server-driven UI.

### How they apply to Pony and livery

**For livery:**
1. **Implement a diff engine** — fingerprint rendered regions, send only changed regions. Highest-value adoption.
2. **Add a hook pipeline** — `attach_hook`/`on_mount` with `{:cont}/{:halt}` reductions, mapped to Pony's `recover`/`consume`.
3. **Implement async tasks** — `assign_async`/`start_async` with `Actor.spawn` + `monitor` + message passing, and an `AsyncResult` loading-state struct.
4. **Implement streams** — a `LiveStream` equivalent for efficient large-list updates.
5. **Build a test harness** — a `client_proxy` equivalent that runs real actors and maintains HTML state for assertions.
6. **Document reconnect semantics** — explicitly implement and document "fresh mount on reconnect" with the `_mounts` counter.

**For the Pony web framework:**
1. The server-driven reactive UI pattern is viable in Pony and maps cleanly to the actor model. Livery proves this.
2. The process-per-connection model scales well with Pony's lightweight actors (Phoenix needs `hibernate_after` to make GenServers cheap; Pony actors are cheap by default).
3. The type system is a genuine advantage: compile-time trait contracts catch missing callbacks that Phoenix catches at runtime.
4. The wire protocol should be JSON (both Phoenix and livery use JSON) — it's the pragmatic choice for WebSocket communication.
5. The diff engine is the single most important optimization to build. Without it, livery sends full renders; with it, livery sends only changes.