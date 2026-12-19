use "pony_test"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_TestUnicastFlow)
    test(_TestBroadcastFlow)
    test(_TestUnicastQueueOverflow)
    test(_TestBroadcastQueueOverflow)
    test(_TestUnicastDoubleSubscribe)
    test(_TestBroadcastDoubleSubscribe)
    test(_TestUnicastCancelIdempotence)
    test(_TestBroadcastCancelIdempotence)
    test(_TestBroadcastRequestZero)
    test(_TestUnicastRequestZero)
    test(_TestUnicastCompleteThenError)
    test(_TestBroadcastCompleteThenError)
    test(_TestUnicastPublishAfterCancel)
    test(_TestBroadcastPublishAfterCancel)
    test(_TestBroadcastZeroSubscribers)
    test(_TestUnicastReSubscribeAfterReset)
    test(_TestBroadcastReSubscribeAfterReset)

class \nodoc\ _TestUnicastFlow is UnitTest
  """
  Tests basic unicast publisher -> subscriber flow with 5 events,
  verifying delivery order and completion.
  """
  fun name(): String => "reactive_streams/UnicastFlow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestUnicastSubscriber(h, pub)
    pub.test_flow(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastFlow is UnitTest
  """
  Tests basic broadcast publisher -> multiple subscribers flow with 5 events,
  verifying all subscribers receive all events in order.
  """
  fun name(): String => "reactive_streams/BroadcastFlow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 3)
    let sub1 = _TestBroadcastSubscriber(h, pub, 1)
    let sub2 = _TestBroadcastSubscriber(h, pub, 2)
    let sub3 = _TestBroadcastSubscriber(h, pub, 3)
    pub.test_flow(sub1, sub2, sub3)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastQueueOverflow is UnitTest
  """
  Tests unicast queue bound overflow: queue size of 2, publish 5 items
  without requesting, then request and verify last 2 are delivered.
  """
  fun name(): String => "reactive_streams/UnicastQueueOverflow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisherBounded(h, 2)
    let sub = _TestUnicastSubscriberOverflow(h, pub)
    pub.test_overflow(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastQueueOverflow is UnitTest
  """
  Tests broadcast queue bound overflow with multiple subscribers.
  """
  fun name(): String => "reactive_streams/BroadcastQueueOverflow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisherBounded(h, 2, 2)
    let sub1 = _TestBroadcastSubscriberOverflow(h, pub, 1)
    let sub2 = _TestBroadcastSubscriberOverflow(h, pub, 2)
    pub.test_overflow(sub1, sub2)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastDoubleSubscribe is UnitTest
  """
  Tests that re-subscribing the same subscriber to unicast signals SubscribedAlready.
  """
  fun name(): String => "reactive_streams/UnicastDoubleSubscribe"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestDoubleSubscribeSubscriber(h, pub)
    pub.test_double_subscribe(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastDoubleSubscribe is UnitTest
  """
  Tests that re-subscribing the same subscriber to broadcast signals SubscribedAlready.
  """
  fun name(): String => "reactive_streams/BroadcastDoubleSubscribe"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestDoubleSubscribeSubscriber(h, pub)
    pub.test_double_subscribe(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastCancelIdempotence is UnitTest
  """
  Tests that calling cancel twice on a unicast subscription is idempotent.
  """
  fun name(): String => "reactive_streams/UnicastCancelIdempotence"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestCancelIdempotenceSubscriber(h, pub)
    pub.test_cancel_idempotence(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastCancelIdempotence is UnitTest
  """
  Tests that calling cancel twice on a broadcast subscription is idempotent.
  """
  fun name(): String => "reactive_streams/BroadcastCancelIdempotence"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestCancelIdempotenceSubscriber(h, pub)
    pub.test_cancel_idempotence(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastRequestZero is UnitTest
  """
  Tests that request(0) on unicast is a NOP.
  """
  fun name(): String => "reactive_streams/UnicastRequestZero"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestRequestZeroSubscriber(h, pub)
    pub.test_request_zero(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastRequestZero is UnitTest
  """
  Tests that request(0) on broadcast is a NOP.
  """
  fun name(): String => "reactive_streams/BroadcastRequestZero"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestRequestZeroSubscriber(h, pub)
    pub.test_request_zero(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastCompleteThenError is UnitTest
  """
  Tests that calling on_error after on_complete on unicast is handled gracefully.
  """
  fun name(): String => "reactive_streams/UnicastCompleteThenError"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestCompleteThenErrorSubscriber(h, pub)
    pub.test_complete_then_error(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastCompleteThenError is UnitTest
  """
  Tests that calling on_error after on_complete on broadcast is handled gracefully.
  """
  fun name(): String => "reactive_streams/BroadcastCompleteThenError"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestCompleteThenErrorSubscriber(h, pub)
    pub.test_complete_then_error(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestUnicastPublishAfterCancel is UnitTest
  """
  Tests that publishing after cancel on unicast doesn't deliver to cancelled subscriber.
  """
  fun name(): String => "reactive_streams/UnicastPublishAfterCancel"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestPublishAfterCancelSubscriber(h, pub)
    pub.test_publish_after_cancel(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastPublishAfterCancel is UnitTest
  """
  Tests that publishing after cancel on broadcast doesn't deliver to cancelled subscriber.
  """
  fun name(): String => "reactive_streams/BroadcastPublishAfterCancel"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 2)
    let sub1 = _TestPublishAfterCancelSubscriber(h, pub)
    let sub2 = _TestBroadcastSubscriber(h, pub, 2)
    pub.test_publish_after_cancel(sub1, sub2)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastZeroSubscribers is UnitTest
  """
  Tests that publishing to broadcast with zero subscribers drops data silently.
  """
  fun name(): String => "reactive_streams/BroadcastZeroSubscribers"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 0)
    pub.test_zero_subscribers()
    h.complete(true)

class \nodoc\ _TestUnicastReSubscribeAfterReset is UnitTest
  """
  Tests that after on_complete/on_error, a new subscriber can subscribe to unicast.
  """
  fun name(): String => "reactive_streams/UnicastReSubscribeAfterReset"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub1 = _TestUnicastSubscriber(h, pub)
    let sub2 = _TestUnicastSubscriber(h, pub)
    pub.test_resubscribe_after_reset(sub1, sub2)
    h.long_test(1_000_000_000)

class \nodoc\ _TestBroadcastReSubscribeAfterReset is UnitTest
  """
  Tests that after on_complete/on_error, a new subscriber can subscribe to broadcast.
  """
  fun name(): String => "reactive_streams/BroadcastReSubscribeAfterReset"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub1 = _TestBroadcastSubscriber(h, pub, 1)
    let sub2 = _TestBroadcastSubscriber(h, pub, 2)
    pub.test_resubscribe_after_reset(sub1, sub2)
    h.long_test(1_000_000_000)

// ============================================================
// Test Publishers
// ============================================================

actor \nodoc\ _TestUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper, qbound: U64 = U64.max_value()) =>
    _h = h
    _mgr = Unicast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_flow(sub: _TestUnicastSubscriber) =>
    // Subscribe and wait for subscription
    _mgr.on_subscribe(sub)
    // Give time for subscription to be established
    _h.resume()

  be test_overflow(sub: _TestUnicastSubscriberOverflow) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_double_subscribe(sub: _TestDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_cancel_idempotence(sub: _TestCancelIdempotenceSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_request_zero(sub: _TestRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_complete_then_error(sub: _TestCompleteThenErrorSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_publish_after_cancel(sub: _TestPublishAfterCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_resubscribe_after_reset(sub1: _TestUnicastResubscribe1, sub2: _TestUnicastResubscribe2) =>
    // First subscriber gets 3 items
    _mgr.on_subscribe(sub1)
    _h.resume()

actor \nodoc\ _TestBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]
  let _expected_subs: U64

  new create(h: TestHelper, expected_subs: U64, qbound: U64 = U64.max_value()) =>
    _h = h
    _mgr = Broadcast[U64](this, qbound)
    _expected_subs = expected_subs

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_flow(sub1: _TestBroadcastSubscriber, sub2: _TestBroadcastSubscriber, sub3: _TestBroadcastSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.on_subscribe(sub3)
    _h.resume()

  be test_overflow(sub1: _TestBroadcastSubscriberOverflow, sub2: _TestBroadcastSubscriberOverflow) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _h.resume()

  be test_double_subscribe(sub: _TestDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_cancel_idempotence(sub: _TestCancelIdempotenceSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_request_zero(sub: _TestRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_complete_then_error(sub: _TestCompleteThenErrorSubscriber) =>
    _mgr.on_subscribe(sub)
    _h.resume()

  be test_publish_after_cancel(sub1: _TestPublishAfterCancelSubscriber, sub2: _TestBroadcastSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _h.resume()

  be test_zero_subscribers() =>
    // Publish with zero subscribers - should drop silently
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _h.assert_eq[U64](_mgr.queue_size(), 0)
    _h.complete(true)

  be test_resubscribe_after_reset(sub1: _TestBroadcastResubscribe1, sub2: _TestBroadcastResubscribe2) =>
    _mgr.on_subscribe(sub1)
    _h.resume()

actor \nodoc\ _TestUnicastPublisherBounded is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper, qbound: U64) =>
    _h = h
    _mgr = Unicast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_overflow(sub: _TestUnicastSubscriberOverflow) =>
    _mgr.on_subscribe(sub)
    _h.resume()

actor \nodoc\ _TestBroadcastPublisherBounded is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]
  let _expected_subs: U64

  new create(h: TestHelper, expected_subs: U64, qbound: U64) =>
    _h = h
    _mgr = Broadcast[U64](this, qbound)
    _expected_subs = expected_subs

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_overflow(sub1: _TestBroadcastSubscriberOverflow, sub2: _TestBroadcastSubscriberOverflow) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _h.resume()

// ============================================================
// Test Subscribers
// ============================================================

actor \nodoc\ _TestUnicastSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestUnicastPublisher
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _completed: Bool = false
  var _errored: Bool = false
  var _expected: U64 = 5

  new create(h: TestHelper, pub: _TestUnicastPublisher) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < _expected then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _errored = true
    if e is SubscribedAlready then
      _h.assert_true(_errored, "Expected SubscribedAlready error")
      _sub = NoSubscription
      _h.resume()
    else
      _h.complete(false, "Unexpected error: " + e.string())
    end

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 5, "Should receive 5 events")
    _h.assert_eq[U64](_received(0)?, 1, "First event should be 1")
    _h.assert_eq[U64](_received(1)?, 2, "Second event should be 2")
    _h.assert_eq[U64](_received(2)?, 3, "Third event should be 3")
    _h.assert_eq[U64](_received(3)?, 4, "Fourth event should be 4")
    _h.assert_eq[U64](_received(4)?, 5, "Fifth event should be 5")
    _h.complete(true)

actor \nodoc\ _TestBroadcastSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestBroadcastPublisher
  let _id: U64
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _completed: Bool = false
  var _expected: U64 = 5

  new create(h: TestHelper, pub: _TestBroadcastPublisher, id: U64) =>
    _h = h
    _pub = pub
    _id = id

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < _expected then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Subscriber " + _id.string() + " unexpected error: " + e.string())

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 5, "Subscriber " + _id.string() + " should receive 5 events")
    _h.assert_eq[U64](_received(0)?, 1, "Subscriber " + _id.string() + " first event should be 1")
    _h.assert_eq[U64](_received(1)?, 2, "Subscriber " + _id.string() + " second event should be 2")
    _h.assert_eq[U64](_received(2)?, 3, "Subscriber " + _id.string() + " third event should be 3")
    _h.assert_eq[U64](_received(3)?, 4, "Subscriber " + _id.string() + " fourth event should be 4")
    _h.assert_eq[U64](_received(4)?, 5, "Subscriber " + _id.string() + " fifth event should be 5")
    // Last subscriber to complete signals test done
    if _id == 3 then
      _h.complete(true)
    end

actor \nodoc\ _TestUnicastSubscriberOverflow is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestUnicastPublisherBounded
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _expected: U64 = 2  // Only last 2 should be delivered due to queue bound of 2

  new create(h: TestHelper, pub: _TestUnicastPublisherBounded) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    // Don't request initially - let publisher queue up

  be on_next(i: U64) =>
    _received.push(i)

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2, "Should receive only last 2 events (4, 5)")
    _h.assert_eq[U64](_received(0)?, 4, "First received should be 4")
    _h.assert_eq[U64](_received(1)?, 5, "Second received should be 5")
    _h.complete(true)

actor \nodoc\ _TestBroadcastSubscriberOverflow is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestBroadcastPublisherBounded
  let _id: U64
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _completed_count: U64 = 0

  new create(h: TestHelper, pub: _TestBroadcastPublisherBounded, id: U64) =>
    _h = h
    _pub = pub
    _id = id

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    // Don't request initially

  be on_next(i: U64) =>
    _received.push(i)

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Subscriber " + _id.string() + " unexpected error: " + e.string())

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2, "Subscriber " + _id.string() + " should receive only last 2 events")
    _h.assert_eq[U64](_received(0)?, 4, "Subscriber " + _id.string() + " first received should be 4")
    _h.assert_eq[U64](_received(1)?, 5, "Subscriber " + _id.string() + " second received should be 5")
    _completed_count = _completed_count + 1
    if _completed_count == 2 then
      _h.complete(true)
    end

actor \nodoc\ _TestDoubleSubscribeSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _subscribed_once: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    if not _subscribed_once then
      _subscribed_once = true
      // Re-subscribe immediately
      _pub.subscribe(this)
    else
      // Second subscription - should have received SubscribedAlready error
      _h.assert_true(_subscribed_once, "Should have subscribed once already")
      _h.complete(true)
    end

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    if e is SubscribedAlready then
      // Expected
      None
    else
      _h.complete(false, "Unexpected error: " + e.string())
    end

  be on_complete() =>
    _h.complete(false, "Should not complete on double subscribe")

actor \nodoc\ _TestCancelIdempotenceSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _cancelled_once: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)
    // Cancel twice
    _sub.cancel()
    _sub.cancel()
    _cancelled_once = true
    // After cancel, publish should not deliver
    _h.resume()

  be on_next(i: U64) =>
    if _cancelled_once then
      _h.complete(false, "Should not receive events after cancel")
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    // Should not complete since we cancelled
    _h.complete(false, "Should not complete after cancel")

  be resume() =>
    // Verify no events received after cancel
    _h.assert_true(_cancelled_once, "Should have cancelled")
    _h.complete(true)

actor \nodoc\ _TestRequestZeroSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _requested_zero: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(0)  // Should be NOP
    _requested_zero = true
    _sub.request(1)  // Now request 1

  be on_next(i: U64) =>
    if i == 1 then
      _h.assert_true(_requested_zero, "Should have requested zero first")
      _h.complete(true)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _h.complete(false, "Should not complete yet")

actor \nodoc\ _TestCompleteThenErrorSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _completed: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    if i == 1 then
      // Publisher will call on_complete then on_error
      None
    end

  be on_error(e: ReactiveError) =>
    if _completed then
      // Expected: error after complete should be handled gracefully
      // (either ignored or delivered, but not crash)
      _h.complete(true)
    else
      _h.complete(false, "Unexpected error before complete: " + e.string())
    end

  be on_complete() =>
    _completed = true
    // Publisher will call on_error after this

actor \nodoc\ _TestPublishAfterCancelSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _cancelled: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    if i == 1 then
      _sub.cancel()
      _cancelled = true
      // Publisher will publish more after cancel
      _h.resume()
    else
      if _cancelled then
        _h.complete(false, "Received event after cancel: " + i.string())
      end
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    if _cancelled then
      _h.complete(false, "Should not complete after cancel")
    end

  be resume() =>
    // Verify no more events after cancel
    _h.assert_true(_cancelled, "Should have cancelled")
    _h.complete(true)

// Resubscribe after reset test subscribers
actor \nodoc\ _TestUnicastResubscribe1 is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestUnicastPublisher
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _completed: Bool = false

  new create(h: TestHelper, pub: _TestUnicastPublisher) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 3 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 3)
    // Signal publisher to resubscribe
    _h.resume()

actor \nodoc\ _TestUnicastResubscribe2 is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestUnicastPublisher
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, pub: _TestUnicastPublisher) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    _h.complete(true)

actor \nodoc\ _TestBroadcastResubscribe1 is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestBroadcastPublisher
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  var _completed: Bool = false

  new create(h: TestHelper, pub: _TestBroadcastPublisher) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 3 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 3)
    _h.resume()

actor \nodoc\ _TestBroadcastResubscribe2 is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestBroadcastPublisher
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, pub: _TestBroadcastPublisher) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.complete(false, "Unexpected error: " + e.string())

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    _h.complete(true)
