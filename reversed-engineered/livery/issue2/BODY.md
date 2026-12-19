# Bug Report: Server-Pushed Events Queued During mount Are Never Flushed

**Repository:** ponylang/livery  
**Severity:** Medium  
**File:** `_connection.pony`  
**Lines:** 43-86, 130-144, 171-175 (with `socket.pony:58-61`)

## Description

`Socket.push_event` documents that events are flushed after the current
render cycle, but the flush only ever runs from `_maybe_rerender`, which is
only reachable from client-initiated message handlers. Events pushed during
`mount` — the single most common place a LiveView server wants to push a
notification — are queued and never sent, while the mount render completes
normally and no error occurs.

## Affected Code

`socket.pony:58-61`:

    fun ref push_event(event: String val, payload: json.JSONValue) =>
      """
      Push a server-initiated event to the client. Events are queued and
      flushed after the current render cycle.
      """
      _pending_events.push((event, payload))

In `_connection.pony`, `_flush_pending_events` (line 171) has exactly one
call site — `_maybe_rerender` (line 144) — and `_maybe_rerender` is only
called from `on_text_message` handlers for client events (lines 105, 121).

The connection open path (`on_open`, lines 43-86) calls `view.mount(
_socket)`, performs the initial render, and returns. It never calls
`_flush_pending_events`. The heartbeat path only sends `heartbeat_ack`
(line 107); it does not flush either.

## Impact

- **Silent message loss:** a LiveView that calls `socket.push_event(...)`
  inside `mount` produces no client-visible message and no error. The
  queued event sits in `_pending_events` until the client happens to
  trigger some later rerender — at which point it arrives arbitrarily
  late, or never.
- **Docs/behavior mismatch:** the documented flush point ("after the
  current render cycle") does not exist for the initial render cycle.
- **Severity:** Medium — any server-push-on-open pattern (toasts,
  notifications, sync state) is broken until the user works around it.

## Steps to Reproduce

1. Define a LiveView whose `mount` calls
   `socket.push_event("notice", JsonString("hello")?)` before/alongside
   `socket.assign(...)`.
2. Connect a WebSocket client to the route.
3. Observe: the client receives the full/split render, but no `push_event`
   message. Sending any client event (e.g. a click bound to
   `handle_event`) finally causes the queued event to arrive — long after
   the "current render cycle".

(Alternatively: instrument `_Connection` — `on_open` contains no call to
`_flush_pending_events`, and it is the only path taken before the first
client message.)

## Expected Behavior

Per the `push_event` docstring, an event queued during `mount` is flushed
right after the initial render in `on_open`.

## Actual Behavior

The event remains queued indefinitely; nothing in the open/heartbeat path
flushes it.

## Suggested Fix

Call `_flush_pending_events()` at the end of `on_open` (after the initial
render), e.g. just before `_view = view`. I made exactly this change in a
from-scratch re-implementation of the connection flow and the pushed event
arrives immediately after the mount render. If this is intentional
behavior instead, the `push_event` docstring should say "flushed after a
rerender cycle" so readers know mount-time pushes are deferred.

## Environment

- livery version: main branch
- Pony version: 0.78.2
- Platform: Linux x86_64

## Additional Context

Found while re-implementing livery's connection flow from scratch as a
study exercise: tracing every caller of `_flush_pending_events` showed the
initial-render path was missing, and wiring the flush after mount was the
minimal change that made the documented contract true.
