# GitHub Issue Drafts — ponylang/livery

Two drafts below. **Issue 1 (README) is the strong one** — zero interpretation needed.
Issue 2 is optional but also evidence-backed. Post as gInAmOsLaMi.

---

## ISSUE 1 — README quick-start example does not compile (missing `PubSub` argument)

**Title:** README quick-start example does not compile (missing `PubSub` argument + wrong type names)

**Body:**

```markdown
The quick-start example in the README doesn't compile against the current API.
Verified on Linux, ponyc 0.78.2, building the README snippet VERBATIM against
the upstream livery package (plus mare, lori, templates, valbytes on the path).

Three separate problems, all in the same code block:

1. Missing `PubSub` constructor argument. README:

       Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
         router.build(), env.err)

   But `Listener.create` (livery/listener.pony:18-24) takes six parameters:

       new create(auth: TCPListenAuth, host: String, port: String,
         routes: Routes val, pub_sub: PubSub tag, out: OutStream tag)

   Compiler output with the README code as written:

       error: argument not assignable to parameter
         argument type is OutStream tag
         parameter type requires PubSub tag^

2. Type name `HtmlTemplate` doesn't exist; the templates package defines
   `HTMLTemplate` (templates/html_template.pony:5).

3. Type name `JsonValue` should be `json.JSONValue` (livery/live_view.pony
   declares `payload: json.JSONValue`).

Reproduction: insert a `let pub_sub = PubSub` and pass it before `env.err`;
add `use json = "json"`; rename to `HTMLTemplate` — the example then compiles
and links cleanly. Suggest fixing the README block so the first copy-paste
works.

Found while re-implementing livery from scratch as a study exercise (Linux).
```

---

## ISSUE 2 — optional: `push_event` during `mount` is not flushed by the documented cycle

**Title:** Docs say server-pushed events are "flushed after the current render cycle", but the initial mount render never flushes them

**Body:**

```markdown
`Socket.push_event` (livery/socket.pony) documents:

    Push a server-initiated event to the client. Events are queued and
    flushed after the current render cycle.

However, in `_Connection`, `_flush_pending_events` is only called from
`_maybe_rerender` (one call site, `_connection.pony:144`). The initial
connection path (`on_open`, `_connection.pony:43-86`) mounts the view and does
the full render, but never calls `_flush_pending_events`.

So if a LiveView calls `socket.push_event(...)` inside `mount`, the event sits
in `_pending_events` until some *later* state change happens to trigger a
rerender — if none happens, it is effectively lost, even though the mount
render completed and the client is connected and waiting.

Expected per the docs: the event flushes right after the mount render.
Either the doc should qualify "render cycle" as "rerender cycle", or `on_open`
should flush after mount.

Linux, ponyc 0.78.2. Discovered while re-implementing the connection flow for
study; I wired the flush after the mount render in my copy and the pushed event
arrives immediately.
```

---

## Internal-only findings (do not post as issues unless we offer a PR)

1. `_last_html` (`_connection.pony:19`) — written at lines 71, 135, 156, 160, never read.
   The `full_html()` call on the split-render path rebuilds the entire page for a discarded
   value (O(n) waste per render).
2. `_render_sink.pony:165-166` — comment claims `_last_html` is used "for error recovery";
   false (see 1).
3. `pub_sub.pony` — emptied topic sets are never removed from `_topics`; unbounded with
   respect to distinct topic names.

A single small PR could cover 1-3: delete the dead field, correct the comment, prune empty
topics. Only if we want a livery PR on the record.
