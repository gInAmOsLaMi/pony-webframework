use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastResubscribeAfterReset)
    test(_ProbeBroadcastResubscribeAfterReset)

class \nodoc\ _ProbeUnicastResubscribeAfterReset is UnitTest
  fun name(): String => "probe/resubscribe_after_reset/unicast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub1 = _ProbeFirstSubscriber(h, pub, h)
    let sub2 = _ProbeSecondSubscriber(h, pub, h)
    pub.test(sub1, sub2)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastResubscribeAfterReset is UnitTest
  fun name(): String => "probe/resubscribe_after_reset/broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub1 = _ProbeFirstSubscriber(h, pub, h)
    let sub2 = _ProbeSecondSubscriber(h, pub, h)
    pub.test(sub1, sub2)
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Unicast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    test_wait(sub1, sub2)

  be test_wait(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub1, sub2)
    else
      _mgr.on_complete()
      test_wait2(sub2)
    end

  be test_wait2(sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait2(sub2)
    else
      _mgr.on_subscribe(sub2)
      _mgr.publish(4)
      _mgr.publish(5)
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

  be test(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    test_wait(sub1, sub2)

  be test_wait(sub1: _ProbeFirstSubscriber, sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub1, sub2)
    else
      _mgr.on_complete()
      test_wait2(sub2)
    end

  be test_wait2(sub2: _ProbeSecondSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait2(sub2)
    else
      _mgr.on_subscribe(sub2)
      _mgr.publish(4)
      _mgr.publish(5)
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeFirstSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, pub: ManagedPublisher[U64], helper: TestHelper) =>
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
    _h.assert_eq[USize](_received.size(), 3)
    try
      _h.assert_eq[U64](_received(0)?, 1)
      _h.assert_eq[U64](_received(1)?, 2)
      _h.assert_eq[U64](_received(2)?, 3)
    end
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end

actor \nodoc\ _ProbeSecondSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _received: Array[U64] = []

  new create(h: TestHelper, pub: ManagedPublisher[U64], helper: TestHelper) =>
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
