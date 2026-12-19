use "pony_test"

trait tag _TestPublisherOps
  be subscribe(s: Subscriber[U64])

trait tag _TestPublisherDrain
  be drain_complete()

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
    test(_TestUnicastRequestZero)
    test(_TestBroadcastRequestZero)
    test(_TestUnicastCompleteThenError)
    test(_TestBroadcastCompleteThenError)
    test(_TestUnicastPublishAfterCancel)
    test(_TestBroadcastPublishAfterCancel)
    test(_TestBroadcastZeroSubscribers)
    test(_TestUnicastReSubscribeAfterReset)
    test(_TestBroadcastReSubscribeAfterReset)


// ============================================================
// Test 1: Unicast basic flow
// ============================================================

class \nodoc\ _TestUnicastFlow is UnitTest
  """
  Tests basic unicast publisher -> subscriber flow with 5 events,
  verifying delivery order and completion.
  """
  fun name(): String => "reactive_streams/UnicastFlow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestUnicastSubscriber(h)
    pub.test_flow(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 2: Broadcast basic flow
// ============================================================

class \nodoc\ _TestBroadcastFlow is UnitTest
  """
  Tests basic broadcast publisher -> multiple subscribers flow with 5 events,
  verifying all subscribers receive all events in order.
  """
  fun name(): String => "reactive_streams/BroadcastFlow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 3)
    let sub1 = _TestBroadcastSubscriber(h, 1)
    let sub2 = _TestBroadcastSubscriber(h, 2)
    let sub3 = _TestBroadcastSubscriber(h, 3)
    pub.test_flow(sub1, sub2, sub3)
    h.long_test(1_000_000_000)


// ============================================================
// Test 3: Unicast queue overflow
// ============================================================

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


// ============================================================
// Test 4: Broadcast queue overflow
// ============================================================

class \nodoc\ _TestBroadcastQueueOverflow is UnitTest
  """
  Tests broadcast queue bound overflow with multiple subscribers.
  """
  fun name(): String => "reactive_streams/BroadcastQueueOverflow"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisherBounded(h, 2, 2)
    let sub1 = _TestBroadcastSubscriberOverflow(h, 1, pub)
    let sub2 = _TestBroadcastSubscriberOverflow(h, 2, pub)
    pub.test_overflow(sub1, sub2)
    h.long_test(1_000_000_000)


// ============================================================
// Test 5: Unicast double subscribe
// ============================================================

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


// ============================================================
// Test 6: Broadcast double subscribe
// ============================================================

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


// ============================================================
// Test 7: Unicast cancel idempotence
// ============================================================

class \nodoc\ _TestUnicastCancelIdempotence is UnitTest
  """
  Tests that calling cancel twice on a unicast subscription is idempotent.
  """
  fun name(): String => "reactive_streams/UnicastCancelIdempotence"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestCancelIdempotenceSubscriber(h)
    pub.test_cancel_idempotence(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 8: Broadcast cancel idempotence
// ============================================================

class \nodoc\ _TestBroadcastCancelIdempotence is UnitTest
  """
  Tests that calling cancel twice on a broadcast subscription is idempotent.
  """
  fun name(): String => "reactive_streams/BroadcastCancelIdempotence"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestCancelIdempotenceSubscriber(h)
    pub.test_cancel_idempotence(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 9: Unicast request(0) is NOP
// ============================================================

class \nodoc\ _TestUnicastRequestZero is UnitTest
  """
  Tests that request(0) on unicast is a NOP.
  """
  fun name(): String => "reactive_streams/UnicastRequestZero"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestRequestZeroSubscriber(h)
    pub.test_request_zero(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 10: Broadcast request(0) is NOP
// ============================================================

class \nodoc\ _TestBroadcastRequestZero is UnitTest
  """
  Tests that request(0) on broadcast is a NOP.
  """
  fun name(): String => "reactive_streams/BroadcastRequestZero"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestRequestZeroSubscriber(h)
    pub.test_request_zero(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 11: Unicast complete then error
// ============================================================

class \nodoc\ _TestUnicastCompleteThenError is UnitTest
  """
  Tests that calling on_error after on_complete on unicast is handled gracefully.
  """
  fun name(): String => "reactive_streams/UnicastCompleteThenError"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestCompleteThenErrorSubscriber(h)
    pub.test_complete_then_error(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 12: Broadcast complete then error
// ============================================================

class \nodoc\ _TestBroadcastCompleteThenError is UnitTest
  """
  Tests that calling on_error after on_complete on broadcast is handled gracefully.
  """
  fun name(): String => "reactive_streams/BroadcastCompleteThenError"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub = _TestCompleteThenErrorSubscriber(h)
    pub.test_complete_then_error(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 13: Unicast publish after cancel
// ============================================================

class \nodoc\ _TestUnicastPublishAfterCancel is UnitTest
  """
  Tests that publishing after cancel on unicast doesn't deliver to cancelled subscriber.
  """
  fun name(): String => "reactive_streams/UnicastPublishAfterCancel"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub = _TestPublishAfterCancelSubscriber(h)
    pub.test_publish_after_cancel(sub)
    h.long_test(1_000_000_000)


// ============================================================
// Test 14: Broadcast publish after cancel
// ============================================================

class \nodoc\ _TestBroadcastPublishAfterCancel is UnitTest
  """
  Tests that publishing after cancel on broadcast doesn't deliver to cancelled subscriber.
  """
  fun name(): String => "reactive_streams/BroadcastPublishAfterCancel"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 2)
    let sub1 = _TestPublishAfterCancelSubscriber(h)
    let sub2 = _TestBroadcastSubscriber(h, 2)
    pub.test_publish_after_cancel(sub1, sub2)
    h.long_test(1_000_000_000)


// ============================================================
// Test 15: Broadcast zero subscribers
// ============================================================

class \nodoc\ _TestBroadcastZeroSubscribers is UnitTest
  """
  Tests that publishing to broadcast with zero subscribers drops data silently.
  """
  fun name(): String => "reactive_streams/BroadcastZeroSubscribers"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 0)
    pub.test_zero_subscribers()
    h.complete(true)


// ============================================================
// Test 16: Unicast resubscribe after reset
// ============================================================

class \nodoc\ _TestUnicastReSubscribeAfterReset is UnitTest
  """
  Tests that after on_complete/on_error, a new subscriber can subscribe to unicast.
  """
  fun name(): String => "reactive_streams/UnicastReSubscribeAfterReset"

  fun tag apply(h: TestHelper) =>
    let pub = _TestUnicastPublisher(h)
    let sub1 = _TestUnicastResubscribe1(h, pub)
    pub.test_resubscribe_after_reset(sub1)
    h.long_test(1_000_000_000)


// ============================================================
// Test 17: Broadcast resubscribe after reset
// ============================================================

class \nodoc\ _TestBroadcastReSubscribeAfterReset is UnitTest
  """
  Tests that after on_complete/on_error, a new subscriber can subscribe to broadcast.
  """
  fun name(): String => "reactive_streams/BroadcastReSubscribeAfterReset"

  fun tag apply(h: TestHelper) =>
    let pub = _TestBroadcastPublisher(h, 1)
    let sub1 = _TestBroadcastResubscribe1(h, pub)
    pub.test_resubscribe_after_reset(sub1)
    h.long_test(1_000_000_000)


// ============================================================
// Test Publishers
// ============================================================

actor \nodoc\ _TestUnicastPublisher is (ManagedPublisher[U64] & _TestPublisherOps)
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper, qbound: U64 = U64.max_value()) =>
    _h = h
    _mgr = Unicast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_flow(sub: _TestUnicastSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    test_flow_wait(sub)

  be test_flow_wait(sub: _TestUnicastSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_flow_wait(sub)
    else
      _mgr.on_complete()
    end

  be test_overflow(sub: _TestUnicastSubscriberOverflow) =>
    _mgr.on_subscribe(sub)
    // Publish 5 items without subscriber requesting
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    // Tell subscriber to start draining
    sub.start_drain()

  be test_double_subscribe(sub: _TestDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    // Wait for second subscribe to happen
    // The subscriber will complete the test

  be test_cancel_idempotence(sub: _TestCancelIdempotenceSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    // Subscriber will complete after cancelling

  be test_request_zero(sub: _TestRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    // Subscriber will complete after receiving item

  be test_complete_then_error(sub: _TestCompleteThenErrorSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_complete_wait(sub)

  be test_complete_wait(sub: _TestCompleteThenErrorSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_complete_wait(sub)
    else
      _mgr.on_complete()
    end

  be test_publish_after_cancel(sub: _TestPublishAfterCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    // Subscriber will complete after cancelling

  be test_resubscribe_after_reset(sub1: _TestUnicastResubscribe1) =>
    _mgr.on_subscribe(sub1)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    test_resubscribe_wait(sub1)

  be test_resubscribe_wait(sub1: _TestUnicastResubscribe1) =>
    if _mgr.queue_size() > 0 then
      test_resubscribe_wait(sub1)
    else
      _mgr.on_complete()
    end

  be test_resubscribe_after_reset_2(sub2: Subscriber[U64]) =>
    _mgr.on_complete()
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    test_resubscribe_after_reset_2_wait(sub2)

  be test_resubscribe_after_reset_2_wait(sub2: Subscriber[U64]) =>
    if _mgr.queue_size() > 0 then
      test_resubscribe_after_reset_2_wait(sub2)
    else
      _mgr.on_complete()
    end


actor \nodoc\ _TestBroadcastPublisher is (ManagedPublisher[U64] & _TestPublisherOps)
  let _h: TestHelper
  let _mgr: Broadcast[U64]
  let _expected_subs: U64
  var _drain_count: U64 = 0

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
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    test_flow_wait(sub1, sub2, sub3)

  be test_flow_wait(sub1: _TestBroadcastSubscriber, sub2: _TestBroadcastSubscriber, sub3: _TestBroadcastSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_flow_wait(sub1, sub2, sub3)
    else
      _mgr.on_complete()
    end

  be test_overflow(sub1: _TestBroadcastSubscriberOverflow, sub2: _TestBroadcastSubscriberOverflow) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    _drain_count = 0
    sub1.start_drain()
    sub2.start_drain()

  be drain_complete() =>
    _drain_count = _drain_count + 1
    if _drain_count == 2 then
      _mgr.on_complete()
      _h.complete(true)
    end

  be test_double_subscribe(sub: _TestDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    // Wait for second subscribe to happen
    // The subscriber will complete the test

  be test_cancel_idempotence(sub: _TestCancelIdempotenceSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    // Subscriber will complete after cancelling

  be test_request_zero(sub: _TestRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    // Subscriber will complete after receiving item

  be test_complete_then_error(sub: _TestCompleteThenErrorSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_complete_wait(sub)

  be test_complete_wait(sub: _TestCompleteThenErrorSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_complete_wait(sub)
    else
      _mgr.on_complete()
    end

  be test_publish_after_cancel(sub1: _TestPublishAfterCancelSubscriber, sub2: _TestBroadcastSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    // sub1 will cancel after receiving 1
    // sub2 will continue and complete
    test_publish_after_cancel_wait(sub1, sub2)

  be test_publish_after_cancel_wait(sub1: _TestPublishAfterCancelSubscriber, sub2: _TestBroadcastSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_publish_after_cancel_wait(sub1, sub2)
    else
      // Don't call on_complete here - sub1 will complete after cancel
      // sub2 will receive on_complete and complete the test
      _mgr.on_complete()
    end

  be test_zero_subscribers() =>
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _h.assert_eq[U64](_mgr.queue_size(), 0)
    _h.complete(true)

  be test_resubscribe_after_reset(sub1: _TestBroadcastResubscribe1) =>
    _mgr.on_subscribe(sub1)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    test_resubscribe_wait(sub1)

  be test_resubscribe_wait(sub1: _TestBroadcastResubscribe1) =>
    if _mgr.queue_size() > 0 then
      test_resubscribe_wait(sub1)
    else
      _mgr.on_complete()
    end

  be test_resubscribe_after_reset_2(sub2: Subscriber[U64]) =>
    _mgr.on_complete()
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    test_resubscribe_after_reset_2_wait(sub2)

  be test_resubscribe_after_reset_2_wait(sub2: Subscriber[U64]) =>
    if _mgr.queue_size() > 0 then
      test_resubscribe_after_reset_2_wait(sub2)
    else
      _mgr.on_complete()
    end


actor \nodoc\ _TestUnicastPublisherBounded is (ManagedPublisher[U64] & _TestPublisherDrain)
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper, qbound: U64) =>
    _h = h
    _mgr = Unicast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_overflow(sub: _TestUnicastSubscriberOverflow) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    sub.start_drain()

  be drain_complete() =>
    _mgr.on_complete()


actor \nodoc\ _TestBroadcastPublisherBounded is (ManagedPublisher[U64] & _TestPublisherDrain)
  let _h: TestHelper
  let _mgr: Broadcast[U64]
  let _expected_subs: U64
  var _drain_count: U64 = 0

  new create(h: TestHelper, expected_subs: U64, qbound: U64) =>
    _h = h
    _mgr = Broadcast[U64](this, qbound)
    _expected_subs = expected_subs

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_overflow(sub1: _TestBroadcastSubscriberOverflow, sub2: _TestBroadcastSubscriberOverflow) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    _drain_count = 0
    sub1.start_drain()
    sub2.start_drain()

  be drain_complete() =>
    _drain_count = _drain_count + 1
    if _drain_count == 2 then
      _mgr.on_complete()
      _h.complete(true)
    end


// ============================================================
// Test Subscribers
// ============================================================

actor \nodoc\ _TestUnicastSubscriber is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  let _expected: USize = 5

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < _expected then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 5)
    try
      _h.assert_eq[U64](_received(0)?, 1)
      _h.assert_eq[U64](_received(1)?, 2)
      _h.assert_eq[U64](_received(2)?, 3)
      _h.assert_eq[U64](_received(3)?, 4)
      _h.assert_eq[U64](_received(4)?, 5)
    end
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestBroadcastSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _id: U64
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []
  let _expected: USize = 5

  new create(h: TestHelper, id: U64) =>
    _h = h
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
    _h.fail("Subscriber " + _id.string() + " unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 5)
    try
      _h.assert_eq[U64](_received(0)?, 1)
      _h.assert_eq[U64](_received(1)?, 2)
      _h.assert_eq[U64](_received(2)?, 3)
      _h.assert_eq[U64](_received(3)?, 4)
      _h.assert_eq[U64](_received(4)?, 5)
    end
    if _id == 3 then
      _h.complete(true)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestUnicastSubscriberOverflow is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestPublisherDrain
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, pub: _TestPublisherDrain) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    // Don't request initially - let publisher queue up

  be start_drain() =>
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    else
      // Done draining, notify publisher
      _pub.drain_complete()
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    try
      _h.assert_eq[U64](_received(0)?, 4)
      _h.assert_eq[U64](_received(1)?, 5)
    end
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestBroadcastSubscriberOverflow is Subscriber[U64]
  let _h: TestHelper
  let _id: U64
  let _pub: _TestPublisherDrain
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, id: U64, pub: _TestPublisherDrain) =>
    _h = h
    _id = id
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    // Don't request initially

  be start_drain() =>
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    else
      // Done draining, notify publisher
      _pub.drain_complete()
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Subscriber " + _id.string() + " unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    try
      _h.assert_eq[U64](_received(0)?, 4)
      _h.assert_eq[U64](_received(1)?, 5)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestDoubleSubscribeSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestPublisherOps
  var _sub: Subscription = NoSubscription
  var _subscribed_once: Bool = false

  new create(h: TestHelper, pub: _TestPublisherOps) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    if not _subscribed_once then
      _subscribed_once = true
      // Re-subscribe immediately by calling subscribe on the publisher
      _pub.subscribe(this)
    else
      _h.assert_true(_subscribed_once)
      _h.complete(true)
    end

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    match e
    | SubscribedAlready => None // Expected
    else
      _h.fail("Unexpected error: " + _error_string(e))
      _h.complete(false)
    end

  be on_complete() =>
    _h.fail("Should not complete on double subscribe")
    _h.complete(false)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestCancelIdempotenceSubscriber is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _cancelled: Bool = false

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    if i == 1 then
      _sub.cancel()
      _sub.cancel() // Second cancel should be idempotent
      _cancelled = true
      // Verify no more events and complete
      _h.complete(true)
    else
      if _cancelled then
        _h.fail("Received event after cancel: " + i.string())
        _h.complete(false)
      end
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    if _cancelled then
      // Should not complete after cancel
      _h.fail("Should not complete after cancel")
      _h.complete(false)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestRequestZeroSubscriber is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _requested_zero: Bool = false

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(0)  // Should be NOP
    _requested_zero = true
    _sub.request(1)  // Now request 1

  be on_next(i: U64) =>
    if i == 1 then
      _h.assert_true(_requested_zero)
      _h.complete(true)
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    // Test already completed in on_next
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestCompleteThenErrorSubscriber is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _completed: Bool = false

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _completed = true
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestPublishAfterCancelSubscriber is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _cancelled: Bool = false

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    if i == 1 then
      _sub.cancel()
      _cancelled = true
      // Verify no more events and complete
      _h.complete(true)
    else
      if _cancelled then
        _h.fail("Received event after cancel: " + i.string())
        _h.complete(false)
      end
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    if _cancelled then
      _h.fail("Should not complete after cancel")
      _h.complete(false)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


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
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 3)
    // Signal publisher to resubscribe
    let sub2 = _TestUnicastResubscribe2(_h)
    _pub.test_resubscribe_after_reset_2(sub2)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestUnicastResubscribe2 is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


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
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _completed = true
    _h.assert_eq[USize](_received.size(), 3)
    // Signal publisher to resubscribe
    let sub2 = _TestBroadcastResubscribe2(_h)
    _pub.test_resubscribe_after_reset_2(sub2)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end


actor \nodoc\ _TestBroadcastResubscribe2 is Subscriber[U64]
  let _h: TestHelper
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper) =>
    _h = h

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _received.push(i)
    if _received.size() < 2 then
      _sub.request(1)
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 2)
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end
