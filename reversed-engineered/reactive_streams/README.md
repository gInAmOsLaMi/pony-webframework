# reversed-engineered reactive_streams

## Real Architecture

This is a re-implementation of the [ponylang/reactive_streams](https://github.com/ponylang/reactive_streams) package, studied from the upstream source at `/home/pony/aslacradio/ponylang/reactive_streams`.

### Request/Demand Model

The reactive streams follows the standard request/demand model:

- **Publisher** provides data elements
- **Subscriber** consumes data elements
- **Subscription** represents the lifecycle, used to signal demand via `request(n)`
- Demand is cumulative - calling `request(n)` adds `n` to the outstanding demand
- Publishers send data in response to demand, up to the requested amount

### Unicast vs Broadcast Semantics

**Unicast** (`Unicast` class):
- One-to-one relationship between publisher and subscriber
- Only one subscriber can exist at a time
- When a new subscriber subscribes, the old one is cancelled
- Queue-based buffering when no pending demand
- `subscriber_count()` returns 0 or 1

**Broadcast** (`Broadcast` class):
- One-to-many relationship - data goes to all subscribers
- Multiple subscribers can exist simultaneously
- Queue with bounded size - oldest data dropped when bound exceeded
- `_min_request` / `_max_request` track pending demand across all subscribers
- `publish(a)` sends to all subscribers with pending demand; others get queued data
- `subscriber_count()` returns the actual number of subscribers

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

### Error Propagation (`reactive_error`)

- `ReactiveError` is a marker trait for errors in the stream
- `SubscribedAlready` - raised when a subscriber tries to subscribe twice (unicast) or to a broadcast that already has them
- `PublisherFull` - raised when a broadcast cannot accept more subscribers (or when unicast's second subscribe to same subscriber)

### Key Differences from Upstream

- Uses `fun ref` methods instead of `be` for interface methods (Pony 0.78 compatibility)
- `try ... ? end` pattern for potentially-failing calls
- `recover ... end` not used - errors are handled via `?` calls and `try` blocks
- `if ... elseif ... end` structure vs separate `if` blocks
- Comments use `//` not `"""`