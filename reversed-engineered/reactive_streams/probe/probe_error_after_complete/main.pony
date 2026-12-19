use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastErrorAfterComplete)
    test(_ProbeBroadcastErrorAfterComplete)

class \nodoc\ _ProbeUnicastErrorAfterComplete is UnitTest
  fun name(): String => "probe/error_after_complete/unicast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbeErrorAfterCompleteSubscriber(h, pub, h)
    pub.test(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastErrorAfterComplete is UnitTest
  fun name(): String => "probe/error_after_complete/broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub = _ProbeErrorAfterCompleteSubscriber(h, pub, h)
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

  be test(sub: _ProbeErrorAfterCompleteSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.on_complete()
    _mgr.on_error(SubscribedAlready)
    sub.test_complete()

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Broadcast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub: _ProbeErrorAfterCompleteSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.on_complete()
    _mgr.on_error(SubscribedAlready)
    sub.test_complete()

actor \nodoc\ _ProbeErrorAfterCompleteSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var completed: Bool = false
  var gotErrorAfterComplete: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64], helper: TestHelper) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    None

  be on_error(e: ReactiveError) =>
    if completed then
      gotErrorAfterComplete = true
    else
      _h.fail("Unexpected error before complete: " + _error_string(e))
      _h.complete(false)
    end

  be on_complete() =>
    completed = true

  be test_complete() =>
    // Upstream behavior: on_error after on_complete is silently ignored
    // (subscriber is removed after on_complete, so on_error is not delivered)
    if gotErrorAfterComplete then
      _h.fail("on_error was delivered after on_complete, but upstream silently ignores it")
      _h.complete(false)
    else
      _h.complete(true)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end
