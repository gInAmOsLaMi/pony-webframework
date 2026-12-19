use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastCompleteAfterCancel)
    test(_ProbeBroadcastCompleteAfterCancel)

class \nodoc\ _ProbeUnicastCompleteAfterCancel is UnitTest
  fun name(): String => "probe/complete_after_cancel/unicast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbeCompleteAfterCancelSubscriber(h, pub, h)
    pub.test(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastCompleteAfterCancel is UnitTest
  fun name(): String => "probe/complete_after_cancel/broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub = _ProbeCompleteAfterCancelSubscriber(h, pub, h)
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

  be test(sub: _ProbeCompleteAfterCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.on_complete()

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Broadcast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test(sub: _ProbeCompleteAfterCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)
    _mgr.on_complete()

actor \nodoc\ _ProbeCompleteAfterCancelSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: ManagedPublisher[U64]
  var _sub: Subscription = NoSubscription
  var _cancelled: Bool = false

  new create(h: TestHelper, pub: ManagedPublisher[U64], helper: TestHelper) =>
    _h = h
    _pub = pub

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    if i == 1 then
      _sub.cancel()
      _cancelled = true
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
      _h.fail("on_complete delivered after cancel, but upstream should not deliver it")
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
