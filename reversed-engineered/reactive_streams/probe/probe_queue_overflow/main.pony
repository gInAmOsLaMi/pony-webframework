use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastQueueOverflow)
    test(_ProbeBroadcastQueueOverflow)

class \nodoc\ _ProbeUnicastQueueOverflow is UnitTest
  fun name(): String => "probe/queue_overflow/unicast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h, 2)
    let sub = _ProbeOverflowSubscriber(h, pub, h)
    pub.test(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastQueueOverflow is UnitTest
  fun name(): String => "probe/queue_overflow/broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h, 2)
    let sub1 = _ProbeOverflowSubscriber(h, pub, h)
    let sub2 = _ProbeOverflowSubscriber(h, pub, h)
    pub.test(sub1, sub2)
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper, qbound: U64) =>
    _h = h
    _mgr = Unicast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub: _ProbeOverflowSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    test_wait(sub)

  be test_wait(sub: _ProbeOverflowSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub)
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper, qbound: U64) =>
    _h = h
    _mgr = Broadcast[U64](this, qbound)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub1: _ProbeOverflowSubscriber, sub2: _ProbeOverflowSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)
    test_wait(sub1, sub2)

  be test_wait(sub1: _ProbeOverflowSubscriber, sub2: _ProbeOverflowSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub1, sub2)
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeOverflowSubscriber is Subscriber[U64]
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
    _h.assert_eq[USize](_received.size(), 2, "Should receive only last 2 items (4, 5)")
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
