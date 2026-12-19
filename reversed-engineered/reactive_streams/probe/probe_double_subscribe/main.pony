use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastSameSubscriber)
    test(_ProbeUnicastDifferentSubscriber)
    test(_ProbeBroadcastSameSubscriber)
    test(_ProbeBroadcastDifferentSubscriber)

class \nodoc\ _ProbeUnicastSameSubscriber is UnitTest
  fun name(): String => "probe/double_subscribe/unicast_same_subscriber"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbeDoubleSubscribeSubscriber(h, pub)
    pub.test_same_subscriber(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeUnicastDifferentSubscriber is UnitTest
  fun name(): String => "probe/double_subscribe/unicast_different_subscriber"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub1 = _ProbeFirstSubscriber(h, pub)
    let sub2 = _ProbeSecondSubscriber(h, pub)
    pub.test_different_subscriber(sub1, sub2)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastSameSubscriber is UnitTest
  fun name(): String => "probe/double_subscribe/broadcast_same_subscriber"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub = _ProbeDoubleSubscribeSubscriber(h, pub)
    pub.test_same_subscriber(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastDifferentSubscriber is UnitTest
  fun name(): String => "probe/double_subscribe/broadcast_different_subscriber"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub1 = _ProbeFirstSubscriber(h, pub)
    let sub2 = _ProbeSecondSubscriber(h, pub)
    pub.test_different_subscriber(sub1, sub2)
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Unicast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_same_subscriber(sub: _ProbeDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_same_wait(sub)

  be test_same_wait(sub: _ProbeDoubleSubscribeSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_same_wait(sub)
    else
      _mgr.on_complete()
    end

  be test_different_subscriber(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.publish(1)
    test_diff_1_wait(sub1, sub2)

  be test_diff_1_wait(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_diff_1_wait(sub1, sub2)
    else
      _mgr.on_subscribe(sub2)
      _mgr.publish(2)
      test_diff_2_wait(sub1, sub2)
    end

  be test_diff_2_wait(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_diff_2_wait(sub1, sub2)
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Broadcast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_same_subscriber(sub: _ProbeDoubleSubscribeSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_same_wait(sub)

  be test_same_wait(sub: _ProbeDoubleSubscribeSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_same_wait(sub)
    else
      _mgr.on_complete()
    end

  be test_different_subscriber(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    test_diff_wait()

  be test_diff_wait() =>
    if _mgr.queue_size() > 0 then
      test_diff_wait()
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeDoubleSubscribeSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _subscribed_once: Bool = false
  var _got_subscribed_already: Bool = false
  var _got_publisher_full: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    if not _subscribed_once then
      _subscribed_once = true
      _pub.subscribe(this)
    else
      // Second subscribe - check what error we got
      None
    end

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    match e
    | SubscribedAlready => _got_subscribed_already = true
    | PublisherFull => _got_publisher_full = true
    else None
    end

  be on_complete() =>
    // Verify we got the expected error
    if _got_subscribed_already then
      _h.assert_true(_got_subscribed_already, "Expected SubscribedAlready for same subscriber re-subscribe")
      _h.complete(true)
    elseif _got_publisher_full then
      _h.assert_true(_got_publisher_full, "Expected PublisherFull for different subscriber")
      _h.complete(true)
    else
      _h.fail("Expected SubscribedAlready or PublisherFull error")
      _h.complete(false)
    end

actor \nodoc\ _ProbeFirstSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    None

  be on_complete() =>
    None

actor \nodoc\ _ProbeSecondSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _got_error: Bool = false
  var _error_type: String = ""

  new create(h: TestHelper, pub: ManagedPublisher[U64]) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    _got_error = true
    match e
    | SubscribedAlready => _error_type = "SubscribedAlready"
    | PublisherFull => _error_type = "PublisherFull"
    else _error_type = "Unknown"
    end

  be on_complete() =>
    if _got_error then
      _h.assert_eq[String](_error_type, "PublisherFull", "Expected PublisherFull for different subscriber on unicast")
      _h.complete(true)
    else
      _h.fail("Expected PublisherFull error for different subscriber")
      _h.complete(false)
    end
