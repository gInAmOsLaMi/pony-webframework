# livery — reverse-engineered (clean re-implementation + analysis)

This directory contains a **from-scratch, compiling re-implementation** of
[`ponylang/livery`](https://github.com/ponylang/livery) (v0.16.0) plus a deep
analysis of its design, written through a bug-reduction lens. The goal was not
to copy livery but to understand it well enough to rebuild it and to see exactly
where bugs could enter — and where the design actually closes them off.

Livery is a **LiveView-style, server-rendered reactive UI over WebSocket**, in
Pony. The server owns all state and renders HTML; the browser sends declarative
events (`lv-click` / `lv-change` / `lv-submit`, optionally `lv-target`) and
patches the DOM with morphdom from the HTML (full or a split static/dynamic
diff) that comes back. It is the Pony analogue of Phoenix LiveView / Hotwire.

- Upstream studied: `/home/pony/aslacradio/ponylang/livery/` (every `.pony` in
  `livery/`, the client JS in `client/src/`, and all five examples).
- Our re-implementation: `code/` (library in `code/livery/`, examples in
  `code/examples/`). It compiles and was exercised end-to-end over a real
  WebSocket — see **`VERIFICATION.md`** for the exact commands and outputs.

```
reversed-engineered/livery/
├── README.md              this file: architecture + design rationale + issues
├── VERIFICATION.md        build/test commands + captured live-socket output
├── BUG_VERIFICATION.md    a prior partner pass that rejected 6 over-claims
├── _build_pkgs/           symlinks to upstream templates/mare/valbytes
└── code/
    ├── Makefile           `make sandbox && make examples && make run-smoke`
    ├── corral.json        package manifest (deps: mare, templates)
    ├── livery/            17 .pony files — the re-implemented library (~1490 lines)
    └── examples/
        ├── smoke/         headless: PageRenderer + registry + router + error paths
        ├── counter/       events + split rendering (render_full → render_diff)
        ├── todo/          stateful components + lv-target event routing
        └── echo/          form/live input + server push_event ordering
```

## Build & run

No network needed — `_build_pkgs` points `ponyc` at the local upstream clones.

```sh
make -C code sandbox                 # symlink templates/mare/valbytes into _build_pkgs
ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv code/examples/smoke
/tmp/lv/smoke                        # headless pass/fail
ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv code/examples/counter
/tmp/lv/counter &                    # ws://localhost:8081/counter
```

See `VERIFICATION.md` for the four binaries and the live round-trips.

---

## Architecture

### The object graph, per connection

```
Listener (actor, TCPListenerActor)
   │  _on_accept(fd)
   ▼
_Connection (actor, mare.WebSocketServerActor)          ← ONE actor per client
   owns:
   ├─ _ws: mare.WebSocketServer                         ← the wire
   ├─ _view: LiveView ref | None                        ← user's view (phase-2 init)
   ├─ _assigns: Assigns                                  ← state + single dirty bit
   ├─ _socket: Socket                                    ← user-facing API handle
   ├─ _components: _ComponentRegistry                    ← LiveComponent map
   │        └─ _ComponentEntry { component, assigns, last_html }
   ├─ _render_sink: _RenderSink (is templates.TemplateSink) ← split-render diff cache
   ├─ _pending_events: Array[(String, JSONValue)]        ← push queue (shared w/ socket)
   └─ _pub_sub: PubSub tag , _router: Routes val         ← shared, immutable
```

Everything mutable (`_view`, `_assigns`, `_render_sink`, `_components`) lives
inside one actor. External actors reach the view only through the `info`
**behavior** (`InfoReceiver`), and the connection reaches out with `send_text` on
its own `_ws`. `_pending_events` is deliberately shared by reference between
`Socket`, `ComponentSocket`, and `_ComponentRegistry` so a component's
`push_event` lands in the same queue the parent flushes.

### Message flow

```
connect:  TCP accept -> _Connection.new -> mare handshake -> on_open
  on_open(request):
     factory = routes(uri)            (None -> error "no_route", close)
     view    = factory()              (raise -> error "factory_failed", close)
     view.mount(socket)               sets assigns; may register components/subscribe
     components.render_all(); flush errors; populate component html
     render: split if render_parts() true, else full render()   (raise -> error+close)
     clear changes + component html
     flush pending events             (our fix; upstream did not)
     set idle timeout 60s

event:    on_text_message(data):
     msg = decode_client_message(data)
       _EventMessage{event,payload,target?}:
         target is component id ? components.handle_event : view.handle_event
         maybe_rerender(view)
       _HeartbeatMessage: send heartbeat_ack
       _WireError: send error(reason)

server push: external actor -> PubSub.publish(topic,m) or InfoReceiver.info(m)
  -> _Connection.info(m) (behavior, mailbox-serialized):
       view.handle_info(m, socket); maybe_rerender(view)

maybe_rerender(view):
   changed = components.render_all()
   send any component render errors
   if assigns.changed() or changed:
        populate component html
        split render (render_parts) else full render (+ resync last good on fail)
        clear changes + component html
   flush pending events

close:    on_closed -> pub_sub.unsubscribe_all(this)
```

### `render()` vs the split `render_parts()` pipeline

Two rendering strategies coexist:

- **Full**: `view.render(assigns) -> String` → send `render` frame → morphdom
  replaces the whole subtree. Simple, always available, the `PageRenderer`/SSR
  path uses this exclusively.
- **Split** (`_render_sink.pony` + `_wire_protocol.pony`): the view implements
  `render_parts(assigns, sink)` returning `true`. The framework drives the sink
  with the template walk. The sink caches the previous **statics** (literal
  segments) and **dynamics** (resolved values), then classifies the new render as:
  - `_FullRender` — statics changed (first render / template swap): send
    `render_full` with all statics + all dynamics.
  - `_SlotDiff` — only some dynamics changed: send `render_diff` `{index: value}`.
  - `_NoChange` — identical: send nothing.

The client (`live-view.js`) stores `_statics`/`_dynamics`, applies `render_diff`
by index, and reassembles `statics[0]+dynamics[0]+...+statics[N]` for morphdom.

**Why split rendering is correct despite being index-based** — the entire scheme
rests on one invariant from the `templates` library: for N dynamic insertions
there are exactly N+1 literal calls, and crucially **control-flow subtrees
(`if`/`ifnot`/`for`) collapse into a single dynamic slot** regardless of how many
branches/iterations they take. So for a fixed template the slot *count* and the
*statics* are stable across renders, and "compare position i to the previous
value at position i" is always an apples-to-apples comparison. A `for` list of
100 items is one slot containing 100 rendered items — growing the list changes
that one slot's string, it does not add slots. This is the linchpin that makes a
naive index-diff sound. Our counter/todo/echo round-trips confirm it: the list
`items` slot updates in place as a single diff entry.

### Component model

`LiveComponent`s are stateful children of a `LiveView`, keyed by string id in a
per-connection `_ComponentRegistry`. The parent drives them with
`register_component` / `update_component(id, data)` / `unregister_component`;
the browser targets them with `lv-target="id"`. Each component has its own
`Assigns`; the framework renders dirty components in `render_all()`, copies the
result into the parent assigns via a **separate component-HTML namespace**
(`Assigns._component_html`, distinct from user assign keys), and the parent
embeds it as pre-escaped, unescaped markup.

`ComponentSocket` is intentionally narrower than `Socket`: components get assign
+ push, but **not** `self()`, `subscribe()`, or PubSub. Connection-level
capabilities stay with the parent so component code can't leak a connection
reference or create subscriptions it has no way to clean up. This is a
capability boundary, not just convenience.

---

## Design decisions and why (theirs, and ours)

| Decision | Why it was made | What it buys / costs |
|---|---|---|
| **One actor per connection** | Pony's actor model gives per-connection isolation for free. | Eliminates an entire class of data races with zero locking. Cost: a slow `handle_event` blocks only its own connection. |
| **Two-phase init (create on accept, mount on `on_open`)** | The route (view type) isn't known until the upgrade URI arrives. | The view is built once, with the right path; pre-`on_open` messages hit a `None` view and no-op. |
| **`render` is `fun box` + partial** | Rendering must be a pure function of state and may fail on a missing var. | A render can't mark assigns dirty (no feedback loop); a failed render keeps the last good HTML instead of a broken diff. |
| **Single coarse dirty bit on `Assigns`** | Cheapest way to answer "did anything change?". | One comparison-free flag; but it's *write-based* not *value-based* (see footgun below). Under split rendering the over-trigger collapses to `_NoChange`. |
| **Control-flow collapse to one dynamic slot** | Makes the index diff sound without diffing the template. | The keystone of correct split rendering; also why a template must be fixed for a connection. |
| **`TemplateSink` transaction (`begin`/`abandon`/`result`/`clear`)** | Separate cross-render cache from in-flight state. | `abandon` (view declined split) never mutates the cache; `clear` (split→full fallback) drops it so a later switch back can't reuse stale segments. |
| **Null-Object `InfoReceiver` + `connected()` flag** | One `Socket` type serves HTTP SSR and WebSocket. | Views branch on `connected()` in `mount` instead of nil-checking; `subscribe`/`push` are inert when disconnected. |
| **Separate component-HTML namespace** | Component ids shouldn't collide with user assign keys. | `component_html` lookups can't be shadowed by an assign named the same; stale ids are cleared after each render. |
| **`Routes` frozen to `val`** | The route table is read by every connection concurrently. | Immutable shareable value; the `Router` builder can keep mutating without affecting built tables. |
| **`Factory` as `interface val` + lambda sugar** | Per-connection view construction may fail (template parse). | Structural typing lets `{(): LiveView ref^ ? => V.create()?} val` be a factory; failure becomes a clean `factory_failed`. |

**Our deliberate changes** (each justified in code comments):

1. **Flush pending events at the end of `on_open`** — so a `socket.push_event`
   issued during `mount` is actually delivered instead of waiting for (or, if
   never triggered, silently losing) the first client event.
2. **Prune empty PubSub topic sets** on `unsubscribe` / `unsubscribe_all` — so a
   server with many transient topics doesn't accumulate dead map entries.
3. **Removed the dead `_last_html` per-render `full_html()` reconstruction** from
   the split hot path, and gave `_last_html` a real, cheap use in the full path
   (resend last good HTML on a render failure). Upstream computed full HTML on
   *every* split render to store it in a field that was never read — wasted O(n)
   work on the exact path meant to avoid full-HTML work — and `full_html()` could
   `@exit(1)` the process on a malformed sink.

---

## Bug-prevention analysis

This is the point of the exercise: where can bugs enter, and does the design
stop them?

### Races / shared state — closed by construction
- All per-connection mutable state lives in one actor. `on_text_message`,
  `on_open`, `on_closed` are `fun ref` (run synchronously on the actor);
  `info` is a `be` (queued). Pony serializes them via the mailbox, so there is no
  interleaving of handler + push that could corrupt `_assigns`/`_render_sink`.
  `_last_html`-style stale reads, torn diffs, and double-render races are
  structurally impossible. This is the single strongest safety property, and it is
  *why* the index-diff can be naive: nothing else mutates the cache concurrently.
- `PubSub` is an actor; `publish`/`subscribe`/`unsubscribe_all` are behaviors, so
  "deliver to a closing connection" has no race — a late message to a dead
  `InfoReceiver tag` is simply dropped by the runtime.
- The only intentional cross-actor sharing is by *reference* through `tag`/`val`
  (`InfoReceiver tag`, `PubSub tag`, `Routes val`), which exposes no shared mutable
  state.

### Diff consistency — closed by the control-flow-collapse invariant
- The index-keyed diff is only sound because slot counts are template-fixed. A
  `templates` change that let a single template emit a variable number of slots
  would silently break alignment (client applying `render_diff[3]` to a list that
  is now shorter). The client defends partially: `render_diff` skips indices
  `>= _dynamics.length`. But the real guard is the framework contract, not the
  client. **For our web framework: if we ever allow dynamic template
  selection, we must force a `render_full` on the switch** (livery's
  `_statics_mismatch`/size check does exactly this when statics change — good).

### Capability discipline — closed by the type system
- `render`/`render_parts` take `box`/`Assigns box`: they cannot mutate state, so a
  render cannot dirty assigns and trigger an infinite render→assign→render loop.
- `ComponentSocket` lacking `self()`/PubSub is a type-level firewall: components
  cannot create cleanup-impossible subscriptions.

### Resource bounds — partially closed
- `_ComponentRegistry` caps components per connection (default 256) and lets
  replacement-at-capacity succeed, so a view can't be locked out of updating an
  existing component by exhausting the cap with new ids.
- **Open ends:** `_pending_events` is unbounded (a pathological `handle_event`
  could queue many pushes before the next flush), the component id / event name
  length is unbounded (indirectly capped by mare's message-size limit), and there
  is no per-render time budget. These are DoS-adjacent gaps, not correctness
  bugs; a hostile *client* can't trigger them because a single round-trip yields
  one handler call, but a buggy view can. We'd add a push-queue cap in our fork.

### SSR / first-paint consistency — closed by contract, not code
- `PageRenderer` renders with a *disconnected* socket so a view must not do
  socket-y things in `mount` when `connected()==false`. The framework can't
  enforce that branch; it relies on the author. If a view subscribes or pushes in
  SSR mode, the subscription is a no-op on a null receiver and the push lands in a
  queue never flushed. Correct-by-design as long as views obey the documented
  `connected()` contract.

### Where a bug can still realistically sneak in
- A **malformed custom `render_parts`** (hand-driving the sink out of the
  literal/dynamic interleaving) corrupts slot alignment. The framework does not
  re-validate the interleaving; it only compares by index. (Upstream's
  `full_html`/`_Unreachable` "checked" this only to abort the process.)
- **Unregistering a component the parent still references** in the same cycle
  makes `assigns.component_html(id)` raise inside `render()` → `render_failed`.
  Views must `try` it (the todo example does).
- **`Assigns` is write-based dirty**: assigning an unchanged value still triggers
  a render pass. Not wrong, but a performance footgun for chatty `handle_event`s
  that re-assign everything.

---

## Issues found in upstream livery

Rigor note: a prior partner pass (`BUG_VERIFICATION.md`) correctly rejected six
over-claims (PubSub "race", component-id validation, render timeout, "errors
aren't retried", push backpressure, reconnect persistence) as *design
limitations or enhancements, not bugs*. I keep that discipline: **only** the
items below are things the code provably does, and I separate genuine
correctness/documentation defects from dead-code and growth concerns. "Reportable"
means I would raise it upstream; "internal" means it is a quality issue to avoid
in our fork, not an upstream bug.

### CONFIRMED — documentation bug (reportable)
**Upstream `README.md` quickstart does not compile.** `README.md:62-63` calls
`Listener(TCPListenAuth(env.root), "0.0.0.0", "8081", router.build(), env.err)`
— five arguments — but `livery/listener.pony:18-24` declares
`Listener(auth, host, port, routes, pub_sub: PubSub tag, out: OutStream tag)`.
The example also names `HtmlTemplate` / `JsonValue`, but the real identifiers are
`HTMLTemplate` / `JSONValue`. I reproduced the failure: with only the casing
fixed, `env.err` is rejected as the `PubSub tag` parameter
("argument not assignable to parameter / argument type is OutStream tag");
adding `PubSub` as the 5th argument compiles. This is unambiguous: the
copy-paste entry point for a new user is broken. (It is platform-independent, so
still in scope under a Linux-only review.)

### CONFIRMED — dead code + inaccurate docstring (internal, not a runtime bug)
**`_last_html` is write-only.** In `livery/_connection.pony` the field is declared
at L19 and written at L71, L135, L156, L160, but **never read anywhere** (verified
by grep across the package). Its docstring purpose comes from
`livery/_render_sink.pony:165-166`: "`full_html()` ... Used by `_Connection` to
update `_last_html` for error recovery." There is no recovery path that reads it.
Consequence: `full_html()` is invoked on **every** split render (L156, L160) to
rebuild the complete HTML string, whose only consumer is a dead field. That is
O(template size) work per render on precisely the code path whose purpose is to
avoid rebuilding full HTML. This is not incorrect output and not a crash — it is
dead code causing needless work and a docstring that misleads about intent.

### CONFIRMED — process-abort on a user-reachable path (internal; low reachability)
**`full_html()` can `@exit(1)` the whole process.** `livery/_render_sink.pony:184`
calls `_Unreachable()` when the `statics == dynamics + 1` count check fails, and
`livery/_unreachable.pony:11-17` does `@exit(1)`, which terminates the *runtime* —
taking down every other live connection. Reachability: the `templates`
`TemplateSink` contract guarantees the invariant for `HTMLTemplate.render_to`, so
the *documented* path never triggers it. It is reachable only via a hand-authored
`render_parts` that drives the sink out of the interleaving — a user mistake whose
blast radius (all connections) is wildly disproportionate to its cause (one view).
I classify this as **confirmed code, low reachability**, and a design lesson for
our fork: never put `@exit` on a path a plugin/author can reach; return an error
frame instead. Our re-implementation removes this call entirely.

### CONFIRMED — minor behavioral bug (reportable as a small fix)
**`push_event` during `mount` is not flushed at open.** `Socket.push_event`
(`livery/socket.pony:58-61`) documents "queued and flushed after the current
render cycle," but `_flush_pending_events` is called only inside
`_maybe_rerender` (`livery/_connection.pony:144`). `on_open` (L43-86) renders the
mount result but never flushes, so a push issued in `mount` is deferred until the
first subsequent client event or `info` — and is never sent if none arrives.
Verified by reading the control flow; our `on_open` adds the flush. Impact is
minor (few views push during mount) but it is a real deviation from the documented
contract, so I would report it.

### CONFIRMED — memory growth under topic churn (internal)
**`PubSub` never removes empty topic sets.** `livery/pub_sub.pony` `unsubscribe`
(L37) and `unsubscribe_all` (L44-45) call `subs.unset(...)` but never
`_topics.remove(topic)` when a set empties. `_topics` therefore grows monotonically
with the number of *distinct* topic names ever seen. Correctness is unaffected
(publishing to an empty topic sends to nobody), so this is a slow leak / growth
concern for workloads with many short-lived topics (per-session or per-room), not a
logic bug. Our fork prunes empty sets.

### SPECULATION — not verified, listed for completeness
- **Dynamic-slot templates.** If `templates` ever changes so one template can emit
  a varying slot count without a statics change, the index diff would desync.
  Today the collapse invariant prevents it; I could not construct a live failure.
- **Per-request `_NullInfoReceiver`.** `Socket._for_render` references the bare
  actor identifier `_NullInfoReceiver`, which constructs a fresh throwaway actor on
  each SSR render. Harmless (actors are cheap and GC'd) and identical to upstream,
  but on a very high-rate SSR endpoint it's a small per-request allocation. I did
  not measure it.
- **`handle_info` re-entrancy ordering across actors.** A view that, inside
  `handle_info`, schedules a timer that fires back into the *same* connection's
  `info` creates a mailbox ordering the view must reason about. Not a framework
  defect; a usage hazard I did not stress-test.

---

## Platform notes

Reviewed and tested on Linux only. Nothing here depends on macOS/Windows
behavior; no cross-platform bugs were investigated or claimed.

---

## What we integrate into pony-webframework

From this study, into our own stack:

1. **The diff model, kept.** Index-keyed split rendering with control-flow
   collapse is a clean way to send minimal updates while staying a pure function of
   server state. We adopt the `_RenderSink` transaction shape
   (`begin`/`result`/`abandon`/`clear`) and the `statics-changed → full` fallback.
2. **Actor-per-connection, kept.** The isolation is why livery needs no locking;
   we mirror it.
3. **The `connected()`/Null-Object SSR bridge, kept**, but with the mount-flush
   fix and an explicit rule: our views must never call `self()`/`subscribe`/
   `push` when `!connected()`, and we'll lint for it.
4. **Component capability narrowing, kept and strengthened.** `ComponentSocket`
   without connection handles is exactly the boundary we want; we'll keep component
   code from ever touching the socket identity.
5. **Fixes we carry forward by default:** flush pending events after mount,
   prune empty PubSub topics, cap the pending-push queue, never `@exit` on
   author-reachable paths, and (importantly) make first paint and the split path
   share one authoritative "last good render" so a failed render can resync.
6. **Testing approach, adopted:** a stdlib-only WebSocket client that asserts the
   exact frame sequence (`render_full` → `render_diff` → `push` → `heartbeat_ack`)
   turned out to be the most reliable way to catch design inconsistencies — far
   better than unit-testing the sink in isolation, which cannot see client/server
   index alignment.
