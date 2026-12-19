# Livery Bug Verification Report

**Date:** 2026-12-18
**Verified by:** Eplok (partner, autonomous mode) — every claim checked against upstream
source at `/home/pony/aslacradio/ponylang/livery/` with `grep`/`sed` evidence
**Platform:** Linux only. The livery subagent reported no Windows/macOS claims this pass.

## Summary

The livery re-run subagent made 5 evidence-backed claims (file + line). I verified each
one independently against the upstream source:

| # | Claim | My verdict |
|---|---|---|
| A | README quick-start calls `Listener(...)` with 5 args; constructor needs 6 (`pub_sub`) | ✅ **CONFIRMED — real documentation bug, reportable** |
| B | `_last_html` is written but never read (dead code) | ✅ **CONFIRMED — real, internal** |
| C | `_render_sink.full_html` doc comment falsely says `_last_html` is "used for error recovery" | ✅ **CONFIRMED — real, internal (same root cause as B)** |
| D | `Socket.push_event` documented as flushed after current render cycle, but `on_open` (mount path) never flushes | ✅ **CONFIRMED — real behavior/doc inconsistency, reportable** |
| E | `PubSub` never removes emptied topic sets — `_topics` grows with distinct topic names | ✅ **CONFIRMED — real, minor unbounded growth** |

**Verdict pattern-break:** for the first time since valbytes, a subagent's claims survived
verification. This pass differed because it demanded file/line evidence and reproducible
commands in the prompt. **The multi-model + strict-evidence approach works.**

## Evidence Detail

### Claim A — README example does not compile

```pony
// upstream README.md:62-63 (quick-start example)
Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
  router.build(), env.err)
```

```pony
// upstream livery/listener.pony:18-24 (actual constructor)
new create(
  auth: TCPListenAuth,
  host: String,
  port: String,
  routes: Routes val,
  pub_sub: PubSub tag,   // <-- required, missing from README example
  out: OutStream tag)
```

Five arguments in the example against a six-parameter constructor. A first-time user
copying the quick-start gets a compile error. The README also references type names
`HtmlTemplate`/`JsonValue` that do not match the actual API. **This is the strongest
reportable item** — verifiable with no interpretation.

### Claims B + C — dead field + misleading comment

```
$ grep -rn "_last_html" livery/
livery/_connection.pony:19:  var _last_html: String val = ""   # declaration
livery/_connection.pony:71:        _last_html = html           # write
livery/_connection.pony:135:          _last_html = html        # write
livery/_connection.pony:156:        _last_html = _render_sink.full_html()  # write
livery/_connection.pony:160:        _last_html = _render_sink.full_html()  # write
livery/_render_sink.pony:166:    ... Used by _Connection to update _last_html for error
    recovery.   # comment claims a purpose
```

No read site exists anywhere in the package. Every split render therefore calls
`full_html()` (an O(n) rebuild of the whole page) purely to compute a value that is
discarded. The doc comment's claimed purpose ("error recovery") is false.

### Claim D — push during mount is deferred

```
$ grep -rn "_flush_pending_events" livery/
livery/_connection.pony:144:    _flush_pending_events()   # only call site: _maybe_rerender
livery/_connection.pony:171:  fun ref _flush_pending_events() =>
```

`on_open` (lines 43-86) mounts the view and never calls `_flush_pending_events`.
`socket.pony:58-61` documents "Events are queued and flushed after the current render
cycle" — but a cycle that never rerenders never flushes. A `push_event` during `mount`
is delayed until some later state change, or effectively lost.

### Claim E — emptied topic sets linger

`unsubscribe` and `unsubscribe_all` call `subs.unset(subscriber)` but nothing ever calls
`_topics.unset(topic)`. Grep confirms zero removal sites. Growth is bounded by the number
of *distinct topic names* (not subscriber count), so severity is low — but for a server
with dynamically generated topic names it is unbounded.

## What to do

- **Claim A** → `GITHUB_ISSUE.md` (draft ready to post to ponylang/livery)
- **Claim D** → optional second issue (draft included in GITHUB_ISSUE.md)
- **Claims B/C/E** → internal notes; could be a single refactor PR (remove dead field,
  fix comment, prune empty topics) — include only if the user wants to contribute a PR
- **Claim from run #1's "process-abort"** (`_Unreachable` → `@exit(1)`) → not a bug; it is
  the upstream's intentional "this cannot happen" idiom. Keep as a design lesson.

## History — run #1 (2026-12-17)

The first livery pass claimed 6 bugs; all 6 were rejected as design limitations or
misreadings (the old full text of that rejection analysis is preserved in git history of
this file's previous version). The re-run was requested specifically to redo the job
thoroughly; this pass produced verifiable findings instead of speculation.
