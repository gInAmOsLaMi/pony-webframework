use "pony_test"
use "/home/pony/aslacradio/ponylang/reactive_streams/reactive_streams"

actor \nodoc\ Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_ProbeBroadcastZeroSubscribers)

class \nodoc\ _ProbeBroadcastZeroSubscribers is UnitTest
  fun name(): String => "probe/zero_subscribers/broadcast"

  fun tag apply(h: TestHelper) =>
    let pub = _ProbeBroadcastPublisher(h)
    pub.test()
    h.long_test(1_000_000_000)

actor \nodoc\ _ProbeBroadcastPublisher is ManagedPublisher[U64]
  let _h: TestHelper
  let _mgr: Broadcast[U64]

  new create(h: TestHelper) =>
    _h = h
    _mgr = Broadcast[U64](this)

  fun ref _subscriber_manager(): SubscriberManager[U64] =>
    _mgr

  be test() =>
    _mgr.publish(1)
    _mgr.publish(2)
    _mgr.publish(3)
    _h.assert_eq[U64](_mgr.queue_size(), 0)
    _h.complete(true)
