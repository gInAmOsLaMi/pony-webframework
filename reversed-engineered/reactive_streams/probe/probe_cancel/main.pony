use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeUnicastCancelIdempotent)
    test(_ProbeUnicastPublishAfterCancel)
    test(_ProbeBroadcastCancelIdempotent)
    test(_ProbeBroadcastPublishAfterCancel)

class \nodoc\ _ProbeUnicastCancelIdempotent is UnitTest
  fun name(): String => "probe/cancel/unicast_idempotent"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbeCancelSubscriber(h, pub, h)
    pub.test_idempotent(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeUnicastPublishAfterCancel is UnitTest
  fun name(): String => "probe/cancel/unicast_publish_after_cancel"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeUnicastPublisher(h)
    let sub = _ProbePublishAfterCancelSubscriber(h, pub, h)
    pub.test_publish_after_cancel(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastCancelIdempotent is UnitTest
  fun name(): String => "probe/cancel/broadcast_idempotent"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub = _ProbeCancelSubscriber(h, pub, h)
    pub.test_idempotent(sub)
    h.long_test(1_000_000_000)

class \nodoc\ _ProbeBroadcastPublishAfterCancel is UnitTest
  fun name(): String => "probe/cancel/broadcast_publish_after_cancel"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    let sub1 = _ProbePublishAfterCancelSubscriber(h, pub, h)
    let sub2 = _ProbeOtherSubscriber(h, pub, h)
    pub.test_publish_after_cancel(sub1, sub2)
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeUnicastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Unicast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Unicast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_idempotent(sub: _ProbeCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)

  be test_publish_after_cancel(sub: _ProbePublishAfterCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Broadcast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_idempotent(sub: _ProbeCancelSubscriber) =>
    _mgr.on_subscribe(sub)
    _mgr.publish(1)

  be test_publish_after_cancel(sub1: _ProbePublishAfterCancelSubscriber, sub2: _ProbeOtherSubscriber) =>
    _mgr.on_subscribe(sub1)
    _mgr.on_subscribe(sub2)
    _mgr.publish(1)

actor \nodoc\ _ProbeCancelSubscriber is Subscriber[U64]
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
      _sub.cancel()
      _cancelled = true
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
    else
      _h.complete(true)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end

actor \nodoc\ _ProbePublishAfterCancelSubscriber is Subscriber[U64]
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
    else
      _h.complete(true)
    end

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end

actor \nodoc\ _ProbeOtherSubscriber is Subscriber[U64]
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

  be on_error(e: ReactiveError) =>
    _h.fail("Unexpected error: " + _error_string(e))
    _h.complete(false)

  be on_complete() =>
    _h.assert_eq[USize](_received.size(), 1)
    try
      _h.assert_eq[U64](_received(0)?, 1)
    end
    _h.complete(true)

  fun _error_string(e: ReactiveError): String =>
    match e
    | SubscribedAlready => "SubscribedAlready"
    | PublisherFull => "PublisherFull"
    else "Unknown"
    end
