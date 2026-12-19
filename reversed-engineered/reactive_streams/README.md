# Reversed-Engineered reactive_streams

This is a clean-room re-implementation of the [ponylang/reactive_streams](https://github.com/ponylang/reactive_streams) package, studied from the upstream source at `/home/pony/aslacradio/ponylang/reactive_streams`.

## Architecture Overview

The reactive_streams package implements the Reactive Streams specification for Pony, providing Publisher, Subscriber, Subscription, and Processor interfaces plus concrete Unicast and Broadcast implementations.

### Core Interfaces

| Interface | Description |
|-----------|-------------|
| `Publisher[A]` | Provides a stream of elements, publishes according to demand |
| `Subscriber[A]` | Consumes elements, signals demand via `Subscription.request(n)` |
| `Subscription` | Represents a 1:1 lifecycle, used to signal demand and cancel |
| `Processor[A, B]` | Both a Subscriber and Publisher (processing stage) |
| `ManagedPublisher[A]` | Trait requiring a `SubscriberManager`, handles subscribe/request/cancel |
| `SubscriberManager[A]` | Interface for managing subscriber list, demand tracking, queue bounds |
| `ReactiveError` | Marker trait for stream errors |
| `SubscribedAlready` | Error: subscriber already subscribed |
| `PublisherFull` | Error: publisher cannot accept more subscribers |

### Demand Model

The implementation follows the standard Reactive Streams request/demand model:

- **Publisher** provides data elements
- **Subscriber** consumes data elements  
- **Subscription** represents the lifecycle, used to signal demand via `request(n)`
- Demand is **cumulative** - calling `request(n)` adds `n` to outstanding demand
- Publishers send data in response to demand, up to the requested amount
- `request(0)` is a NOP (no operation) - explicitly checked in `_Subscription.request`

### Unicast vs Broadcast Semantics

#### Unicast (`Unicast[A]` class)
- **One-to-one** relationship between publisher and subscriber
- Only **one subscriber** can exist at a time
- When a new subscriber subscribes, the old one is cancelled
- Queue-based buffering when no pending demand
- `subscriber_count()` returns 0 or 1
- Simple `_request` counter tracks pending demand for the single subscriber

#### Broadcast (`Broadcast[A]` class)
- **One-to-many** relationship - data goes to all subscribers
- **Multiple subscribers** can exist simultaneously
- Queue with bounded size - oldest data dropped when bound exceeded
- **`_min_request` / `_max_request`** track pending demand across all subscribers
- `publish(a)` sends to all subscribers with pending demand; others get queued data
- Each subscriber has independent `queue_position` tracking their read position
- `_adjust_queue()` removes queue elements no longer needed by any subscriber
- `subscriber_count()` returns actual number of subscribers

### Subscriber Manager Role

The `SubscriberManager` interface defines the contract that a `ManagedPublisher` must implement:

- `min_request()` - lowest request count across all subscribers
- `max_request()` - highest request count across all subscribers
- `queue_bound()` - maximum queue size
- `queue_size()` - current queue occupancy
- `subscriber_count()` - number of subscribers
- `publish(a)` - send data to subscribers
- `on_complete()` - signal stream termination
- `on_error(e)` - signal error to all subscribers
- `on_subscribe(sub)` - called when a subscriber subscribes
- `on_request(sub, n)` - called when demand is signaled
- `on_cancel(sub)` - called when a subscriber cancels

### Error Propagation

- `ReactiveError` is a marker trait for errors in the stream
- `SubscribedAlready` - raised when a subscriber tries to subscribe twice (unicast) or to a broadcast that already has them
- `PublisherFull` - raised when a broadcast cannot accept more subscribers (or when unicast's second subscribe is from a different subscriber)
- Both `on_complete()` and `on_error(e)` call `_reset()` which clears the subscriber map, queue, and request counters

### Key Differences from Plain Notifier Usage

| Aspect | Reactive Streams | Plain Notifier |
|--------|------------------|----------------|
| Backpressure | Explicit demand via `request(n)` | None (push-only) |
| Flow control | Subscriber controls rate | Publisher controls rate |
| Queue bounds | Configurable, with drop policy | Typically unbounded |
| Cancellation | Explicit `cancel()` | Implicit (drop reference) |
| Error handling | `on_error` terminal signal | Ad-hoc |
| Completion | `on_complete` terminal signal | Ad-hoc |
| Multiple subscribers | Broadcast supports natively | Manual fan-out |

### For SSE Pipelines

The reactive_streams patterns are well-suited for Server-Sent Events (SSE) pipelines:

1. **Demand-driven**: Client (browser) controls flow via `request(n)` - matches SSE's natural backpressure
2. **Broadcast semantics**: Multiple clients can subscribe to the same event stream
3. **Queue bounds**: Prevents memory exhaustion with slow clients
4. **Clean cancellation**: Client disconnect maps to `cancel()`
5. **Error propagation**: Server errors propagate to all clients via `on_error`
6. **Completion**: Stream end signaled via `on_complete`

The main difference from plain Notifier: reactive_streams requires the subscriber to explicitly request data, making backpressure explicit rather than implicit.

### Pony 0.78 API Compliance

This implementation handles the following 0.78 API changes:
- `Promise.then` removed → not used
- `then`, `until`, `tag` are keywords → avoided
- Multi-line anonymous functions use `{(a: T)(captures) => ...}` syntax
- String operations use `at()`, `find()`, `rfind()` with STRING arguments
- Array indexes are `USize`
- Map uses `contains`/`get_or_else`/`update` (no `.get()`)
- Actor `fun` is `box` by default, mutating methods use `fun ref`
- Destructive field reads: `_field = replacement` returns old value
- Generics on traits with caps: explicit `#share` constraints as needed

## Files

```
code/
├── reactive_streams.pony      # Package docstring
├── publisher.pony             # Publisher interface
├── subscriber.pony            # Subscriber interface
├── subscription.pony          # Subscription interface + NoSubscription
├── processor.pony             # Processor interface
├── managed_publisher.pony     # ManagedPublisher trait
├── subscriber_manager.pony    # SubscriberManager interface + _Subscription
├── reactive_error.pony        # ReactiveError + SubscribedAlready + PublisherFull
├── unicast.pony               # Unicast implementation
├── broadcast.pony             # Broadcast implementation
└── test.pony                  # Comprehensive test suite (17 tests)
```

## Building

```bash
ponyc -Dopenssl_3.0.x --debug --thin-lto -o <outdir> code/
```

## Testing

```bash
cd <outdir> && ./code
```

All 17 tests pass, covering:
- Basic unicast/broadcast flow (5 events, verify order/completion)
- Queue overflow with bounded queues
- Double subscribe handling
- Cancel idempotence
- request(0) NOP behavior
- Complete-then-error handling
- Publish-after-cancel handling
- Zero-subscriber publish
- Resubscribe after reset

## Upstream Probes

See `POTENTIAL_UPSTREAM_BUGS.md` for executed probe results against the upstream package.
