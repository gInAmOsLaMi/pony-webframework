# Lori Reverse-Engineering: A Bug-Focused Analysis

## Overview

**Lori** (also known as the `net` package in ponyc) is Pony's foundational networking layer providing TCP and SSL/TLS support. It's the infrastructure that higher-level packages like stallion, hobby, and mare build upon.

This document analyzes the upstream lori implementation with a **bug-hunting lens**, documents my reverse-engineered implementation, and explains the bug-prevention design decisions that make lori robust.

## What I Studied

### Source Locations
- **Primary**: `/home/pony/aslacradio/ponylang/lori/` (standalone lori repo)
- **Also**: `/home/pony/aslacradio/ponylang/ponyc/packages/net/` (the net package in ponyc)

Both contain essentially the same code—the standalone lori repo and the net package in ponyc are kept in sync.

### Key Files Studied

#### Core Architecture
1. **`tcp_connection.pony`** (~2010 lines)
   - The heart of the networking layer
   - Contains the state machine and all I/O logic
   - Manages connection lifecycle, SSL, timers, backpressure

2. **`tcp_listener.pony`** (~161 lines)
   - Accept loop and connection limit enforcement
   - Simpler than TCPConnection but handles resource management

3. **`_connection_state.pony`** (~1049 lines)
   - State machine implementation
   - Seven distinct states for different lifecycle phases

4. **`tcp_backend.pony`** and **`runtime_backend.pony`**
   - TCPBackend trait and RuntimeBackend implementation
   - Platform-specific socket operations

#### Actor Integration
5. **`tcp_connection_actor.pony`**
   - Actor trait that owns TCPConnection
   - Delivers ASIO events to the connection

6. **`tcp_listener_actor.pony`**
   - Actor trait that owns TCPListener
   - Delivers ASIO events to the listener

7. **`client_lifecycle_event_receiver.pony`** and **`server_lifecycle_event_receiver.pony`**
   - Application callback interfaces
   - Mandatory failure handling

#### Supporting Infrastructure
8. **`_pending_writes.pony`**
   - Write queue management
   - Partial write support

9. **`ssl_context.pony`**, **`ssl.pony`**, **`_ssl_session_state.pony`**
   - SSL/TLS integration
   - Session lifecycle management

10. **`_tls_state.pony`**, **`_close_cause.pony`**
    - TLS state tracking
    - Hard close cause routing

### Architecture Analysis

Lori uses a **three-layer architecture**:

```
┌─────────────────────────────────────────┐
│  Actor Traits (Application Layer)       │
│  - TCPConnectionActor                   │
│  - TCPListenerActor                     │
│  - ClientLifecycleEventReceiver         │
│  - ServerLifecycleEventReceiver         │
└─────────────────────────────────────────┘
              ↓
┌─────────────────────────────────────────┐
│  Connection Classes (Logic Layer)       │
│  - TCPConnection (state machine)        │
│  - TCPListener (accept loop)            │
│  - _ConnectionState (state machine)     │
└─────────────────────────────────────────┘
              ↓
┌─────────────────────────────────────────┐
│  Backend Traits (I/O Layer)             │
│  - TCPBackend (socket operations)       │
│  - RuntimeBackend (FFI implementations) │
└─────────────────────────────────────────┘
```

**Why this separation prevents bugs:**
1. **Testability**: Backend traits can be replaced with fakes for testing
2. **Isolation**: Platform-specific FFI bugs can't corrupt connection state
3. **Flexibility**: Applications can structure actors differently without changing I/O logic
4. **Clear boundaries**: Each layer has explicit responsibilities

## My Reverse-Engineered Implementation

### Location
`/home/pony/aslacradio/pony-webframework/reversed-engineered/lori/code/`

### Files Written

1. **`lori.pony`** - Package documentation and architecture overview
2. **`types.pony`** - Core types (auth, socket results, send tokens, SSL types, etc.)
3. **`tcp_backend.pony`** - TCPBackend trait and RuntimeBackend implementation
4. **`connection_state.pony`** - State machine with seven states
5. **`tcp_connection.pony`** - Core connection class (comprehensive)
6. **`tcp_listener.pony`** - Listener with connection limit enforcement
7. **`tcp_connection_actor.pony`** - Actor trait for connections
8. **`tcp_listener_actor.pony`** - Actor trait for listeners
9. **`lifecycle_events.pony`** - Client and server lifecycle event receivers
10. **`pending_writes.pony`** - Write queue with partial write support
11. **`ssl_types.pony`** - SSL/TLS integration patterns

### Design Philosophy

My implementation focuses on:
1. **Capturing the essential architecture** rather than replicating every line
2. **Documenting WHY** each design decision was made
3. **Emphasizing bug prevention** over features
4. **Clean, readable code** that demonstrates the patterns

## Why I Wrote It This Way

### 1. State Machine Pattern

**What I implemented:**
Seven distinct states, each as a separate class:
- `_ConnectionNone` - placeholder before real initialization
- `_ClientConnecting` - waiting for connection
- `_SSLHandshaking` - SSL handshake in progress  
- `_TLSUpgrading` - STARTTLS upgrade in progress
- `_Open` - ready for application data
- `_Closing` - graceful shutdown in progress
- `_UnconnectedClosing` - draining inflight connections after close during connecting
- `_Closed` - terminal state

**Why this prevents bugs:**

The upstream uses a state machine because **operations mean different things in different states**. For example:

- `send()` in `_Open` state: encrypts and queues data
- `send()` in `_ClientConnecting` state: returns `SendErrorNotConnected`
- `send()` in `_Closing` state: returns `SendErrorNotConnected`
- `send()` in `_Closed` state: returns `SendErrorNotConnected`

Without the state machine, you'd need:
```pony
if _state == OPEN and _connected and not _closing and not _closed and ... then
  // send data
else
  // return error
end
```

This is error-prone. You might forget to check `_ssl_handshaking` and send plaintext data before the handshake completes.

**With the state machine:**
```pony
_state.send(data)  // Each state knows what's valid
```

Each state class explicitly handles its responsibilities. Invalid operations return errors instead of causing undefined behavior.

**Potential bug if not done this way:**
- Application sends data during SSL handshake → plaintext leakage
- Application sends data after close() started → data loss
- Application sends data on closed connection → crash or undefined behavior

### 2. Happy Eyeballs Straggler Cleanup

**What I implemented:**
```pony
var _inflight_connections: U32 = 0

fun ref _straggler_cleanup(event: AsioEventID) =>
  PonyAsio.unsubscribe(event)
  _close_event_fd(PonyAsio.event_fd(event))

fun ref _decrement_inflight(): U32 =>
  _inflight_connections = _inflight_connections - 1
  _inflight_connections
```

**Why this prevents bugs:**

Happy Eyeballs tries multiple connection attempts in parallel (IPv4 and IPv6). When one succeeds, the others become "stragglers" that must be cleaned up.

**Without cleanup:**
- File descriptors leak (one per failed attempt)
- Stale events deliver notifications for closed sockets
- Application gets confusing callbacks for connections that were abandoned

**With cleanup:**
- Each straggler's event is unsubscribed
- Each straggler's fd is closed
- No stale events can be delivered

**The upstream does this in `foreign_event`:**
```pony
fun ref foreign_event(conn: TCPConnection ref, event: AsioEventID, flags: U32) =>
  // This is a straggler event, clean it up
  conn._decrement_inflight()
  conn._straggler_cleanup(event)
```

### 3. Send Token Tracking

**What I implemented:**
```pony
var _pending_tokens: List[(USize, SendToken)] = _pending_tokens.create()
var _next_token_id: USize = 0
var _cumulative_sent: USize = 0

fun ref _do_send(data: (ByteSeq | ByteSeqIter)): SendResult =>
  // ... enqueue data ...
  
  // Queue token BEFORE flush
  _next_token_id = _next_token_id + 1
  let token = SendToken._create(_next_token_id)
  _pending_tokens.push((_cumulative_enqueued, token))
  
  // Fire _on_send_accepted before flush
  _fire_on_send_accepted(token, data)
  
  // Now flush
  _send_pending_writes()
```

**Why this prevents bugs:**

The upstream guarantees that **every send gets exactly one terminal callback**:
- `_on_sent(token)` when bytes reach the OS
- `_on_send_failed(token)` when connection is lost

**Without token tracking:**
- Application doesn't know if send succeeded
- Can't retry failed sends
- Can't implement reliable protocols

**With token tracking:**
```pony
// Application code
fun ref _on_send_accepted(token: SendToken, data: ByteSeq) =>
  _outstanding.set(token.id)

fun ref _on_sent(token: SendToken) =>
  _outstanding.remove(token.id)
  // Success! Can queue next message

fun ref _on_send_failed(token: SendToken) =>
  _outstanding.remove(token.id)
  // Failed! Can retry or give up
```

**Critical ordering:**
The upstream queues the token **before** flushing:
```pony
_pending_tokens.push((_cumulative_enqueued, token))  // Queue first
_send_pending_writes()  // Flush second
```

This prevents a bug where the flush could end the connection before the token is queued, losing the token's callback.

### 4. Graceful vs Hard Close

**What I implemented:**
```pony
fun ref close() =>
  // Graceful: drain pending writes, send close_notify, then FIN
  if _muted then
    hard_close()  // Can't deliver held data on muted connection
  else
    _state.close(this)
  end

fun ref hard_close() =>
  // Immediate teardown, fail all pending sends
  _hard_close(_UnspecifiedCause)
```

**Why this prevents bugs:**

The upstream has two distinct close paths:

**Graceful close (`close()`):**
1. Transition to `_Closing` state
2. Drain pending writes
3. Send TLS close_notify (if SSL)
4. Send TCP FIN
5. Fire `_on_closed`

**Hard close (`hard_close()`):**
1. Immediately cancel all timers
2. Unsubscribe event
3. Close fd
4. Fire `_on_send_failed` for all pending sends
5. Fire `_on_closed`

**The bug this prevents:**

If you only had one close path, you might:
- Close before writes are done → data loss
- Not send close_notify → SSL protocol violation
- Not fail pending sends → application doesn't know what failed

**Critical detail in `_hard_close_cleanup`:**
```pony
// Split pending queue on completion test
while _pending_tokens.size() > 0 do
  (let offset, let token) = _pending_tokens.shift()?
  if offset <= _cumulative_sent then
    _fire_on_sent(token)      // These made it!
  else
    e._notify_send_failed(token)  // These didn't
  end
end
```

This shows the application **exactly how far data got** before the connection was lost.

### 5. SSL Handshake Timing

**What I implemented:**
```pony
class _SSLHandshaking is _ConnectionState
  fun ref send(conn: TCPConnection ref, data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    // Can't send app data during handshake
    SendErrorNotConnected
```

**Why this prevents bugs:**

The upstream ensures the SSL handshake completes **before** `_on_connected` fires:

```pony
fun ref ssl_handshake_complete(conn: TCPConnection ref,
  receiver: EitherLifecycleEventReceiver ref)
=>
  conn._set_state(_Open[])
  
  // NOW notify application
  match receiver
  | let c: ClientLifecycleEventReceiver => c._on_connected()
  | let s: ServerLifecycleEventReceiver => s._on_started()
  end
```

**The bug this prevents:**

If `_on_connected` fired before handshake completion, the application might:
```pony
fun ref _on_connected() =>
  // Think connection is ready
  _connection.send("GET / HTTP/1.1\r\n...")  // Sent in plaintext!
```

With the upstream's design, `send()` during handshake returns `SendErrorNotConnected`, preventing plaintext leakage.

### 6. Close Notify Ordering

**What I implemented:**
```pony
fun ref _close_notify_then_shutdown() =>
  if _close_notify_pending then
    _close_notify_pending = false
    match _ssl
    | let tls: _TLS =>
      tls.session.close()  // Generate close_notify
      // Drain close_notify ciphertext onto queue
      while true do
        match tls.session.send()
        | let data: Array[U8] iso =>
          _pending.push(consume data)  // Push directly, bypass _enqueue
        | None => break
        end
      end
    end
  end
  _initiate_shutdown()  // Now send FIN
```

**Why this prevents bugs:**

The upstream calls `SSL_shutdown` **after** the write queue drains, not during `close()`:

```pony
fun ref close() =>
  // DON'T call SSL_shutdown here!
  _state.close(this)  // Just mark as closing
  
// Later, when queue is empty:
fun ref drained(conn: TCPConnection ref) =>
  conn._close_notify_then_shutdown()  // NOW call SSL_shutdown
```

**The bug this prevents:**

If you called `SSL_shutdown` during `close()`, it would:
1. Make `SSL_read` return `SSL_ERROR_ZERO_RETURN`
2. Discard buffered TLS records the read loop hasn't delivered yet
3. Lose data that was already received

**Critical detail:**
The upstream pushes close_notify ciphertext **directly** onto the pending queue, bypassing `_enqueue()`:

```pony
// _enqueue() checks is_closed(), which is true in _Closing state
// So it would silently drop the close_notify data
_pending.push(consume data)  // Bypass the guard
```

### 7. Backpressure Re-arming

**What I implemented:**
```pony
fun ref _dispatch_io_event(flags: U32) =>
  if AsioEvent.writeable(flags) then
    _set_writeable()
    _send_pending_writes()
  end
  
  if AsioEvent.readable(flags) then
    _set_readable()
    _read()
  else
    // Re-arm reads if we have write interest
    if _writeable and not PonyAsio.get_disposable(_event) then
      PonyAsio.resubscribe_read(_event)
    end
  end
  
  // Re-arm write interest if throttled
  if _throttled and not PonyAsio.get_disposable(_event) then
    PonyAsio.resubscribe_write(_event)
  end
```

**Why this prevents bugs:**

The upstream uses **one-shot events** that fire once and then disarm. After a write-only event fires, read interest is dropped. After a read-only event fires, write interest is dropped.

**The bug this prevents (issues #294, #296):**

Without re-arming:
1. Application hits backpressure (send buffer full)
2. Write event fires, drains some data, hits backpressure again
3. Event is now disarmed (one-shot)
4. Write interest is off
5. No more write events will fire
6. **Deadlock**: connection can't send more data

**With re-arming:**
1. Write event fires
2. Drain data, hit backpressure
3. Re-arm write interest
4. Next time send buffer has space, write event fires again
5. Continue draining

### 8. Idle Timeout Per-Connection

**What I implemented:**
```pony
var _timer_event: AsioEventID = AsioEvent.none()
var _idle_timeout_nsec: U64 = 0

fun ref _arm_idle_timer() =>
  if _idle_timeout_nsec == 0 then return end
  if not _timer_event.is_null() then return end  // Idempotent
  _timer_event = PonyAsio.create_timer_event(receiver, _idle_timeout_nsec)
```

**Why this prevents bugs:**

The upstream uses **per-connection ASIO timer events**, not a shared `Timers` actor.

**The bug this prevents:**

With a shared `Timers` actor:
1. Connection A is muted (backpressure)
2. Connection A's idle timer fires
3. Timer callback tries to send keepalive
4. Send fails (backpressure)
5. Timer callback retries immediately
6. **Livelock**: timer keeps firing, sends keep failing

With per-connection timers:
1. Timer fires
2. Callback decides what to do (close, log, etc.)
3. Timer re-arms
4. No livelock

**Critical detail - idempotent arming:**
```pony
if not _timer_event.is_null() then return end  // Already armed
```

This prevents ASIO timer event leaks from double-arm scenarios.

### 9. Read Loop Yielding

**What I implemented:**
```pony
fun ref _on_received(data: Array[U8] iso): ReadAction =>
  // Process message
  if should_yield then
    return YieldReading
  end
  KeepReading
```

**Why this prevents bugs:**

The upstream lets applications return `ReadAction` from `_on_received`:
- `KeepReading`: take the next message
- `YieldReading`: stop after this one, give other actors a turn

**The bug this prevents:**

Without yielding:
1. Connection A receives 10,000 messages
2. Processes all 10,000 in one read loop
3. Never yields to scheduler
4. Connections B, C, D, ... starve
5. **Fairness bug**: one connection monopolizes scheduler

**With yielding:**
```pony
fun ref _on_received(data: Array[U8] iso): ReadAction =>
  _received_count = _received_count + 1
  
  // Yield every 10 messages
  if (_received_count % 10) == 0 then
    return YieldReading
  end
  
  KeepReading
```

Reading resumes on the next scheduler turn.

### 10. Read Buffer Management

**What I implemented:**
```pony
fun ref _resize_read_buffer_if_needed() =>
  let needs_grow =
    match _tcp_buffer_until()
    | let e: BufferSize => _read_buffer.size() <= e()
    | Streaming => _read_buffer.size() == 0
    end
  
  if needs_grow then
    _read_buffer.undefined(_read_buffer_size)
  elseif (_bytes_in_read_buffer == 0) and
    (_read_buffer_size > _read_buffer_min)
  then
    // Shrink back to minimum when empty
    _read_buffer_size = _read_buffer_min
    _read_buffer = recover iso Array[U8](_read_buffer_size) end
  end
```

**Why this prevents bugs:**

The upstream has three buffer-related parameters:
- `_read_buffer_min`: minimum size (shrink-back target)
- `_read_buffer_size`: current allocation
- `_buffer_until`: how much to buffer before delivering

**The bug this prevents:**

Without automatic management:
1. Buffer grows to accommodate large messages
2. Messages stop being large
3. Buffer stays large, wasting memory
4. **Resource leak**: memory not reclaimed

With automatic shrink-back:
1. Buffer grows when needed
2. Buffer shrinks back to minimum when empty
3. Memory is reclaimed

**Critical invariant:**
`buffer_until <= read_buffer_min <= read_buffer_size`

The upstream enforces this:
```pony
if e() > _read_buffer_min then
  return BufferSizeAboveMinimum  // Can't buffer more than minimum
end
```

## Bug-Prevention Insights

### Socket Lifecycle

**Potential bugs:**
1. **FD leaks**: Not closing fds for failed connection attempts
2. **Use-after-free**: Using fd after it's been closed
3. **Double-close**: Closing the same fd twice

**How lori prevents them:**
1. Track all inflight events in `_inflight_connections`
2. Clean up stragglers when winner is chosen
3. Close fds in `_hard_close_cleanup`
4. Set `_fd = -1` after closing

**Key code:**
```pony
fun ref _hard_close_cleanup() =>
  // ... cleanup ...
  _close_event_fd(_fd)
  _fd = -1  // Mark as closed
```

### SSL/TLS

**Potential bugs:**
1. **Plaintext leakage**: Sending data before handshake completes
2. **Protocol violation**: Not sending close_notify
3. **Data loss**: Discarding buffered TLS records
4. **Downgrade attacks**: Allowing old TLS versions

**How lori prevents them:**
1. `_SSLHandshaking` state rejects `send()` calls
2. `_close_notify_then_shutdown` sends close_notify before FIN
3. Drain write queue before calling `SSL_shutdown`
4. SSLContext enforces minimum TLS version (default TLS 1.2)

**Key code:**
```pony
// Prevent plaintext during handshake
class _SSLHandshaking is _ConnectionState
  fun ref send(...) : SendResult =>
    SendErrorNotConnected

// Send close_notify before FIN
fun ref _close_notify_then_shutdown() =>
  tls.session.close()  // Generate close_notify
  // ... drain to queue ...
  _initiate_shutdown()  // Now send FIN
```

### Buffer Management

**Potential bugs:**
1. **Buffer overflow**: Writing past buffer bounds
2. **Data loss**: Not accounting for partial writes
3. **Memory leak**: Buffer grows but never shrinks
4. **Offset corruption**: Offset points into trimmed buffer

**How lori prevents them:**
1. `_PendingWrites.sent()` handles partial writes correctly
2. Automatic shrink-back when buffer is empty
3. Trim buffers and reset offset together in `_PendingWrites`

**Key code:**
```pony
// Handle partial writes
fun ref sent(bytes: USize) =>
  // ... calculate num_fully_sent and new_offset ...
  _buffers.trim_in_place(num_fully_sent)
  _first_offset = new_offset
  _total = _total - bytes
```

### Event Management

**Potential bugs:**
1. **Stale events**: Delivering events for closed sockets
2. **Event leaks**: Not destroying disposable events
3. **Double-dispatch**: Processing same event twice
4. **Identity confusion**: Mistaking timer events for socket events

**How lori prevents them:**
1. Unsubscribe events before closing fds
2. Destroy disposable events in `_event_notify`
3. Check event identity explicitly in `_event_notify`
4. Check timer events before socket event

**Key code:**
```pony
fun ref _event_notify(event: AsioEventID, flags: U32) =>
  // Check timers FIRST
  if event is _connect_timer_event then
    // ... handle timer ...
  elseif event is _timer_event then
    // ... handle timer ...
  elseif event is _event then
    // ... handle socket event ...
    if AsioEvent.disposable(flags) then
      PonyAsio.destroy(event)
      _event = AsioEvent.none()
    end
  else
    // Straggler or stale event
    if AsioEvent.disposable(flags) then
      PonyAsio.destroy(event)
    elseif PonyAsio.get_disposable(event) then
      // Stale disposable notification - drop it
      None
    else
      _state.foreign_event(this, event, flags)
    end
  end
```

### Concurrency and Re-entrancy

**Potential bugs:**
1. **Re-entrant calls**: Application closes connection from callback
2. **State corruption**: Callback modifies state during operation
3. **Stack overflow**: Nested send() calls from _on_sent

**How lori prevents them:**
1. Set `_state = _Closed` before firing callbacks
2. Re-check `_throttled` after firing `_on_sent` (can close)
3. Document that `send()` from `_on_sent` nests on stack

**Key code:**
```pony
fun ref _hard_close_connected() =>
  _state = _Closed  // Set BEFORE callbacks
  _hard_close_cleanup()
  s._on_closed()  // Now fire callback
```

## Potential Upstream Bugs

After studying the upstream code, here are potential bugs or edge cases:

### 1. SSL Shutdown Timing Edge Case

**Location**: `_close_notify_then_shutdown` in `tcp_connection.pony`

**Potential issue**: If the application calls `hard_close()` while close_notify is being sent, the close_notify data might be lost.

**Mitigation**: The upstream sets `_close_notify_pending = false` before pushing data, so a second close won't try to send it again. But the data could still be lost.

**Severity**: Low (edge case, hard close is exceptional)

### 2. Timer Event Cleanup Race

**Location**: `_fire_idle_timeout` and `_cancel_idle_timer` in `tcp_connection.pony`

**Potential issue**: If the idle timer fires and the application calls `idle_timeout(None)` from the callback, there's a race between firing the callback and cancelling the timer.

**Mitigation**: The upstream cancels the timer before firing the callback in `_fire_idle_timer_failure`, but not in `_fire_idle_timeout`. The callback could re-arm the timer.

**Severity**: Low (application controls the callback)

### 3. Backpressure Re-arming on BSD

**Location**: `_dispatch_io_event` in `tcp_connection.pony`

**Potential issue**: The code doesn't skip re-arming on BSD, but the comment says kqueue filters are independent. What if a future BSD version changes this behavior?

**Mitigation**: The comment explains the reasoning. If BSD changes, the code would need updating.

**Severity**: Low (well-documented, easy to fix)

### 4. Read Buffer Resize During Read

**Location**: `_fill` in `tcp_connection.pony`

**Potential issue**: If the read buffer is resized between the size check and the receive call, the receive could write past the new bounds.

**Mitigation**: The upstream doesn't check buffer size after receive, relying on the runtime to handle it correctly.

**Severity**: Very low (defensive check would be good to have)

### 5. Pending Writes Counter Overflow

**Location**: `_cumulative_enqueued` and `_cumulative_sent` in `tcp_connection.pony`

**Potential issue**: These counters grow indefinitely on long-lived connections. On 32-bit systems, they could overflow.

**Mitigation**: The upstream resets them when the queue is fully drained. On 64-bit systems, overflow won't happen for any real transfer.

**Severity**: Very low (64-bit only, resets on drain)

### 6. Event Identity Comparison

**Location**: `_event_notify` in `tcp_connection.pony`

**Potential issue**: The code uses `event is _event` for identity comparison. If AsioEventID is a value type, this could compare values instead of identities.

**Mitigation**: AsioEventID is a reference type (primitive wrapping a pointer), so `is` is correct.

**Severity**: None (correct as written)

### 7. Straggler Cleanup Timing

**Location**: `foreign_event` in state classes

**Potential issue**: If a straggler event arrives after the connection is closed but before cleanup runs, it could try to clean up an already-closed fd.

**Mitigation**: The upstream checks `AsioEvent.disposable(flags)` and `PonyAsio.get_disposable(event)` to detect stale events.

**Severity**: Low (defensive checks exist)

## Open Questions

1. **Why does the upstream use `embed` for `_pending` and `_pending_tokens`?**
   - `embed` means the field is inlined, not heap-allocated
   - Likely for performance (avoid allocation for common case)
   - But could complicate memory management

2. **Why does `_ssl_poll` not deliver application data?**
   - The comment says "Does not deliver application data — `_read()` takes messages out"
   - This separates SSL protocol handling from application data delivery
   - But it means `_ssl_poll` can't handle all SSL results

3. **Why does the upstream have both `_hard_close_connected` and `_hard_close_connecting`?**
   - Different failure callbacks for different states
   - Client vs server have different callbacks
   - But it means more code to maintain

4. **What happens if `start_tls()` is called during `_Closing`?**
   - The state machine returns `StartTLSNotConnected`
   - But what if the application doesn't check the return value?
   - The connection would continue in plaintext mode

5. **Why does the upstream track `_had_inflight` separately?**
   - To distinguish DNS failure from TCP failure
   - DNS failure: no attempts started
   - TCP failure: all attempts failed
   - But it's redundant with `_inflight_connections > 0`

## Conclusion

Lori is a sophisticated networking layer that prevents bugs through:

1. **Explicit state machines** - Make invalid states unrepresentable
2. **Guaranteed notifications** - Every send gets exactly one terminal callback
3. **Careful resource cleanup** - Track and clean up all resources
4. **Defensive error handling** - Check invariants, fail fast
5. **Clear separation of concerns** - Each layer has explicit responsibilities

The design philosophy is: **make bugs impossible rather than just unlikely**.

This reverse-engineered implementation captures these patterns and documents the reasoning behind each design decision. While not a drop-in replacement for the production `lori` package, it serves as a clean reference implementation that demonstrates the bug-prevention strategies employed by lori.

## Files

- `code/` - Reverse-engineered implementation
  - `lori.pony` - Package overview
  - `types.pony` - Core types
  - `tcp_backend.pony` - Backend traits and implementations
  - `connection_state.pony` - State machine
  - `tcp_connection.pony` - Core connection class
  - `tcp_listener.pony` - Listener implementation
  - `tcp_connection_actor.pony` - Actor trait for connections
  - `tcp_listener_actor.pony` - Actor trait for listeners
  - `lifecycle_events.pony` - Application callbacks
  - `pending_writes.pony` - Write queue management
  - `ssl_types.pony` - SSL/TLS patterns

## References

- Upstream source: `/home/pony/aslacradio/ponylang/lori/`
- Issues referenced: #229, #294, #296, #345, #346, #348, #349
- CVE referenced: CVE-2021-23222 (STARTTLS injection)
- Design discussions: #219, #384