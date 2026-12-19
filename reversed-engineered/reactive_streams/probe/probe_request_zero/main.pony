use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeRequestZeroUnicast)
    test(_ProbeRequestZeroBroadcast)

class \nodoc\ _ProbeRequestZeroUnicast is UnitTest
  fun name(): String => "probe/request_zero_unicast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbeRequestZeroSubscriber(h, pub)
    pub.test(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeRequestZeroBroadcast is UnitTest
  fun name(): String => "probe/request_zero_broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h, 1)
    let sub = _ProbeRequestZeroSubscriber(h, pub)
    pub.test(sub)
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Unicast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub: _ProbeRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_wait(sub)

  be test_wait(sub: _ProbeRequestZeroSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub)
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]
  let _expected: U64

  new create(h: TestHelper, expected: U64) =>
    _h = h
    _mgr = Broadcast[U64](this)
    _expected = expected

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub: _ProbeRequestZeroSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    test_wait(sub)

  be test_wait(sub: _ProbeRequestZeroSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_wait(sub)
    else
      _mgr.on_complete()
    end

actor \nodoc\ _ProbeRequestZeroSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _requested_zero: Bool = false
  var _received: Bool = false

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
      _received = true
    end

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    if _received then
      _h.assert_true(_requested_zero, "request(0) should be NOP, item should be received after request(1)")
      _h.complete(true)
    else
      _h.fail("Item not received after request(1)")
      _h.complete(false)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end
