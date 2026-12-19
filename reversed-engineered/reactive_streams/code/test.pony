use "pony_test"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_TestOne)

class \nodoc\ _TestOne is UnitTest
  fun name(): String => "reactive_streams/One"

  fun tag apply(h: TestHelper) =>
    let pub = _TestPublisher(h)
    let sub = _TestSubscriber(h, pub)
    pub.test_one(sub)
    h.long_test(1_000_000_000)

actor \nodoc\ _TestPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: SubscriberManager[U64]
  let _subs: U64

  new create(h: TestHelper, subs: U64, qbounds: U64 = U64.max_value()) =>
    _h = h
    _mgr = Unicast[U64](this, qbounds)
    _subs = subs

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test_one(sub: _TestSubscriber) =>
    if _mgr.subscriber_count() < _subs then
      test_one(sub)
      return
    end

    _h.assert_eq[U64](_mgr.subscriber_count(), _subs)
    _h.assert_eq[U64](_mgr.queue_size(), 0)
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _mgr.publish(4)
    _mgr.publish(5)

    test_one_2(sub)

  be test_one_2(sub: _TestSubscriber) =>
    if _mgr.queue_size() > 0 then
      test_one_2(sub)
    else
      sub.test_one_2()
    end

  be subscribe(s: Subscriber[U64]) =>
    _mgr.on_subscribe(s)

  be on_request(s: Subscriber[U64], n: U64) =>
    _mgr.on_request(s, n)

  be on_cancel(s: Subscriber[U64]) =>
    _mgr.on_cancel(s)

actor \nodoc\ _TestSubscriber is Subscriber[U64]
  let _h: TestHelper
  let _pub: _TestPublisher
  var _sub: Subscription = NoSubscription
  var _sum: U64 = 0

  new create(h: TestHelper, pub: _TestPublisher) =>
    _h = h
    _pub = pub
    _pub.subscribe(this)

  be on_subscribe(sub: Subscription iso) =>
    _sub = consume sub
    _sub.request(1)

  be on_next(i: U64) =>
    _sum = _sum + i
    _sub.request(1)

  be on_error(e: ReactiveError) =>
    None

  be on_complete() =>
    None

  be test_one_2() =>
    _h.assert_eq[U64](_sum, 15)
    _h.complete(true)