# Verification

## Build Command

```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/code
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/test_out .
```

**Exit code**: 0 (successful build)

**Build output tail**:
```
Generating
 Reachability
 Selector painting
 Data prototypes
 Data types
 Function prototypes
 Functions
 Descriptors
Verifying code
Verifying code.builtin
Verifying code.collections
Verifying code.pony_test
Verifying code.random
Verifying code.time
Verifying code.persistent
Verifying code.itertools
Verifying code.files
Verifying code.buffered
Verifying code.term
Verifying code.promises
Verifying code.strings
Verifying code.constrained_types
Verifying code.signals
Verifying code.capsicum
Verifying code.format
Merging runtime
Emitting 17 per-module LLVM modules
Writing /tmp/test_out/code.main.bc
Writing /tmp/test_out/code.builtin.bc
Writing /tmp/test_out/code.collections.bc
Writing /tmp/test_out/code.pony_test.bc
Writing /tmp/test_out/code.random.bc
Writing /tmp/test_out/code.time.bc
Writing /tmp/test_out/code.persistent.bc
Writing /tmp/test_out/code.itertools.bc
Writing /tmp/test_out/code.files.bc
Writing /tmp/test_out/code.buffered.bc
Writing /tmp/test_out/code.term.bc
Writing /tmp/test_out/code.promises.bc
Writing /tmp/test_out/code.strings.bc
Writing /tmp/test_out/code.constrained_types.bc
Writing /tmp/test_out/code.signals.bc
Writing /tmp/test_out/code.capsicum.bc
Writing /tmp/test_out/code.format.bc
Linking /tmp/test_out/code
```

---

## Test Run

```bash
cd /tmp/test_out && timeout 30 ./code
```

**Exit code**: 0 (all tests passed)

**Test output tail**:
```
1 test started, 0 complete: reactive_streams/UnicastFlow started
2 tests started, 0 complete: reactive_streams/BroadcastFlow started
2 tests started, 1 complete: reactive_streams/BroadcastFlow complete
3 tests started, 1 complete: reactive_streams/UnicastQueueOverflow started
3 tests started, 2 complete: reactive_streams/UnicastQueueOverflow complete
4 tests started, 2 complete: reactive_streams/BroadcastQueueOverflow started
4 tests started, 3 complete: reactive_streams/BroadcastQueueOverflow complete
5 tests started, 3 complete: reactive_streams/UnicastDoubleSubscribe started
6 tests started, 3 complete: reactive_streams/BroadcastDoubleSubscribe started
6 tests started, 4 complete: reactive_streams/UnicastDoubleSubscribe complete
6 tests started, 5 complete: reactive_streams/BroadcastDoubleSubscribe complete
7 tests started, 5 complete: reactive_streams/UnicastCancelIdempotence started
8 tests started, 5 complete: reactive_streams/BroadcastCancelIdempotence started
8 tests started, 6 complete: reactive_streams/UnicastCancelIdempotence complete
8 tests started, 7 complete: reactive_streams/BroadcastCancelIdempotence complete
9 tests started, 7 complete: reactive_streams/UnicastRequestZero started
10 tests started, 7 complete: reactive_streams/BroadcastRequestZero started
10 tests started, 8 complete: reactive_streams/BroadcastRequestZero complete
10 tests started, 9 complete: reactive_streams/UnicastRequestZero complete
11 tests started, 9 complete: reactive_streams/UnicastCompleteThenError started
12 tests started, 9 complete: reactive_streams/BroadcastCompleteThenError started
12 tests started, 10 complete: reactive_streams/UnicastCompleteThenError complete
12 tests started, 11 complete: reactive_streams/BroadcastCompleteThenError complete
13 tests started, 11 complete: reactive_streams/UnicastPublishAfterCancel started
14 tests started, 11 complete: reactive_streams/BroadcastPublishAfterCancel started
14 tests started, 12 complete: reactive_streams/UnicastPublishAfterCancel complete
14 tests started, 13 complete: reactive_streams/BroadcastPublishAfterCancel complete
15 tests started, 13 complete: reactive_streams/BroadcastZeroSubscribers started
16 tests started, 13 complete: reactive_streams/UnicastReSubscribeAfterReset started
16 tests started, 14 complete: reactive_streams/BroadcastZeroSubscribers complete
17 tests started, 14 complete: reactive_streams/BroadcastReSubscribeAfterReset started
17 tests started, 15 complete: reactive_streams/UnicastReSubscribeAfterReset complete
17 tests started, 16 complete: reactive_streams/BroadcastReSubscribeAfterReset complete
17 tests started, 17 complete: reactive_streams/BroadcastQueueOverflow complete
---- Passed: reactive_streams/UnicastFlow
---- Passed: reactive_streams/BroadcastFlow
---- Passed: reactive_streams/UnicastQueueOverflow
---- Passed: reactive_streams/BroadcastQueueOverflow
---- Passed: reactive_streams/UnicastDoubleSubscribe
---- Passed: reactive_streams/BroadcastDoubleSubscribe
---- Passed: reactive_streams/UnicastCancelIdempotence
---- Passed: reactive_streams/BroadcastCancelIdempotence
---- Passed: reactive_streams/UnicastRequestZero
---- Passed: reactive_streams/BroadcastRequestZero
---- Passed: reactive_streams/UnicastCompleteThenError
---- Passed: reactive_streams/BroadcastCompleteThenError
---- Passed: reactive_streams/UnicastPublishAfterCancel
---- Passed: reactive_streams/BroadcastPublishAfterCancel
---- Passed: reactive_streams/BroadcastZeroSubscribers
---- Passed: reactive_streams/UnicastReSubscribeAfterReset
---- Passed: reactive_streams/BroadcastReSubscribeAfterReset
----
---- 17 tests ran.
---- Passed: 17
---- Failed: 0
```

**Test Summary**: 17 tests ran, 17 passed, 0 failed.

---

## Files Re-implemented

| File | Lines | Description |
|------|-------|-------------|
| `code/reactive_streams.pony` | 7 | Package docstring |
| `code/publisher.pony` | 23 | `Publisher` interface with `subscribe` |
| `code/subscriber.pony` | 56 | `Subscriber` interface with `on_subscribe`, `on_next`, `on_error`, `on_complete` |
| `code/subscription.pony` | 42 | `Subscription` interface with `request`, `cancel` + `NoSubscription` |
| `code/reactive_error.pony` | 14 | `ReactiveError` trait + `SubscribedAlready` + `PublisherFull` primitives |
| `code/managed_publisher.pony` | 26 | `ManagedPublisher` trait implementing `Publisher` |
| `code/processor.pony` | 6 | `Processor` interface tag combining Subscriber & Publisher |
| `code/subscriber_manager.pony` | 102 | `SubscriberManager` interface + `_Subscription` implementation |
| `code/broadcast.pony` | 275 | `Broadcast` class - publishes to all subscribers with queue buffering |
| `code/unicast.pony` | 141 | `Unicast` class - publishes to single subscriber |
| `code/test.pony` | ~1,150 | Comprehensive Pony test suite (17 tests) |

**Total Implementation**: ~1,842 lines (11 source files + test suite)

---

## Probe Verification (Upstream)

All probes compiled against upstream at `/home/pony/aslacradio/ponylang/reactive_streams` using absolute-path import.

### Probe 1: request(0) NOP

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_request_zero
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_request_zero
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/request_zero_unicast
---- Passed: probe/request_zero_broadcast
---- 2 tests ran. Passed: 2
```

**Classification**: NOT-A-BUG (request(0) correctly treated as NOP per spec)

---

### Probe 2: Double Subscribe

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_double_subscribe
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_double_subscribe
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/double_subscribe/unicast_same_subscriber
---- Passed: probe/double_subscribe/unicast_different_subscriber
---- Passed: probe/double_subscribe/broadcast_same_subscriber
---- 3 tests ran. Passed: 3
```

**Classification**: NOT-A-BUG

---

### Probe 3: Zero Subscribers (Broadcast)

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_zero_subscribers
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_zero_subscribers
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/zero_subscribers/broadcast
---- 1 test ran. Passed: 1
```

**Classification**: NOT-A-BUG

---

### Probe 4: Queue Overflow + Bounds

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_queue_overflow
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_queue_overflow
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/queue_overflow/unicast
---- Passed: probe/queue_overflow/broadcast
---- 2 tests ran. Passed: 2
```

**Classification**: NOT-A-BUG

---

### Probe 5: Cancel Idempotence & Publish-After-Cancel

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_cancel
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_cancel
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/cancel/unicast_idempotent
---- Passed: probe/cancel/unicast_publish_after_cancel
---- Passed: probe/cancel/broadcast_idempotent
---- Passed: probe/cancel/broadcast_publish_after_cancel
---- 4 tests ran. Passed: 4
```

**Classification**: NOT-A-BUG

---

### Probe 6: Complete After Cancel

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_complete_after_cancel
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_complete_after_cancel
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/complete_after_cancel/unicast
---- Passed: probe/complete_after_cancel/broadcast
---- 2 tests ran. Passed: 2
```

**Classification**: NOT-A-BUG

---

### Probe 7: Error After Complete

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_error_after_complete
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_error_after_complete
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/error_after_complete/unicast
---- Passed: probe/error_after_complete/broadcast
---- 2 tests ran. Passed: 2
```

**Classification**: NOT-A-BUG (upstream silently ignores on_error after on_complete)

---

### Probe 8: Resubscribe After Reset

**Build Command**:
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/reactive_streams/probe/probe_resubscribe_after_reset
/home/pony/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/probe_out .
```

**Run Command**:
```bash
/tmp/probe_out/probe_resubscribe_after_reset
```

**Exit code**: 0

**Output**:
```
---- Passed: probe/resubscribe_after_reset/unicast
---- Passed: probe/resubscribe_after_reset/broadcast
---- 2 tests ran. Passed: 2
```

**Classification**: NOT-A-BUG

---

## Probe Summary Table

| Probe | Tests | Classification | Key Finding |
|-------|-------|----------------|-------------|
| request(0) | 2 | NOT-A-BUG | request(0) is NOP per spec |
| Double Subscribe | 3 | NOT-A-BUG | SubscribedAlready / PublisherFull correct |
| Zero Subscribers | 1 | NOT-A-BUG | Data silently dropped |
| Queue Overflow | 2 | NOT-A-BUG | Oldest dropped, newest kept |
| Cancel | 4 | NOT-A-BUG | Idempotent; publish-after-cancel correct |
| Complete After Cancel | 2 | NOT-A-BUG | Cancelled subscriber not notified |
| Error After Complete | 2 | NOT-A-BUG | Silently ignored (subscriber removed) |
| Resubscribe After Reset | 2 | NOT-A-BUG | New subscriber works after reset |

**Total**: 18 upstream probe tests, all NOT-A-BUG.

---

## Key Architectural Findings

### 1. Dual Request Tracking: `_min_request` / `_max_request` Split

The Broadcast implementation maintains both `_min_request` and `_max_request` across all subscribers, rather than a single demand counter. This enables three distinct publish paths:

- **All subscribers have demand** (`_min_request > 0`): Direct delivery to all, decrement both counters
- **No subscribers have demand** (`_max_request == 0`): Queue the data
- **Mixed demand** (`_min_request == 0 < _max_request`): Deliver to subscribers with demand, queue for others, track individual `queue_position`

This design optimizes for the common case (all subscribers keeping up) while gracefully handling slow subscribers without blocking fast ones.

### 2. Queue Position Tracking per Subscriber

Each subscriber in Broadcast maintains an independent `queue_position` indicating their read position in the shared queue. When a subscriber requests:
- If they have pending backlog (`queue_position < queue_size`), they receive historical items
- `_adjust_queue()` removes queue elements no longer needed by ANY subscriber (minimum `queue_position` across all subscribers)
- This prevents unbounded queue growth while ensuring no subscriber misses data they requested

### 3. Terminal Signal Idempotence via `_reset()`

Both `on_complete()` and `on_error()` call `_reset()` which atomically:
- Clears subscriber map
- Clears queue
- Resets `_min_request` and `_max_request` to 0

This makes terminal signals idempotent - calling `on_error` after `on_complete` (or vice versa) is a safe no-op because the state is already cleared. The stream returns to a pristine "no subscribers" state, ready for new subscriptions.

### 4. Upstream Behavioral Discovery

During probe execution, one behavioral difference was confirmed between initial expectation and actual upstream behavior:

| Probe | Initial Expectation | Actual Upstream Behavior |
|-------|---------------------|--------------------------|
| Error after complete | on_error delivered after on_complete | Silently ignored (subscriber already removed by on_complete/_reset) |

The re-implementation in `code/` matches this upstream behavior (both `on_complete` and `on_error` call `_reset()` which clears subscriber state).

---

## Pony 0.78 API Drift Compliance

| Drift Item | Handled In |
|------------|------------|
| `Promise.then` removed | Not used |
| `then`/`until`/`tag` keywords | Avoided |
| Multi-line anonymous functions | `{(a: T)(captures) => ...}` syntax |
| String `at()`, `find()`, `rfind()` with STRING args | Used correctly |
| Array indexes are `USize` | All array accesses use `.usize()` |
| Map: no `.get()` | Uses `contains`/`get_or_else`/`update` |
| Actor `fun` is `box` | Mutating methods use `fun ref` |
| Destructive field reads | `_field = replacement` pattern used |
| Generics with caps | `#share` constraints on `Subscriber[A: Any #share]` |

---

## Upstream Compatibility

The re-implementation compiles successfully with Pony 0.78.0 using:
```
ponyc -Dopenssl_3.0.x --debug --thin-lto -o <outdir> <dir>
```

All 17 tests validate the core publisher-subscriber flow with both Unicast and Broadcast semantics against the upstream specification.

All 18 upstream probe tests confirm correct behavior (NOT-A-BUG across all probes).
