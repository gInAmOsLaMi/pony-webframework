#!/usr/bin/env python3
import os

# Write all files
files = {}

# publisher.pony
files['publisher.pony'] = """interface tag Publisher[A: Any #share]
  be subscribe(s: Subscriber[A])
"""

# subscriber.pony
files['subscriber.pony'] = """interface tag Subscriber[A: Any #share]
  be on_subscribe(s: Subscription iso)
  be on_next(a: A)
  be on_error(e: ReactiveError)
  be on_complete()
"""

# subscription.pony
files['subscription.pony'] = """interface Subscription
  fun ref request(n: U64)
  fun ref cancel()
"""

# reactive_error.pony
files['reactive_error.pony'] = """trait val ReactiveError
primitive SubscribedAlready is ReactiveError
primitive PublisherFull is ReactiveError
"""

# managed_publisher.pony
files['managed_publisher.pony'] = """trait tag ManagedPublisher[A: Any #share] is Publisher[A]
  be subscribe(s: Subscriber[A])
  be on_request(s: Subscriber[A], n: U64)
  be on_cancel(s: Subscriber[A])
"""

# processor.pony
files['processor.pony'] = """interface tag Processor[A: Any #share, B: Any #share] is
  (Subscriber[A] & Publisher[B])
"""

# subscriber_manager.pony
files['subscriber_manager.pony'] = """interface SubscriberManager[A: Any #share]
  fun min_request(): U64
  fun max_request(): U64
  fun queue_bound(): U64
  fun queue_size(): U64
  fun subscriber_count(): U64
  fun ref publish(a: A)
  fun ref on_complete()
  fun ref on_error(e: ReactiveError)
  fun ref on_subscribe(sub: Subscriber[A])
  fun ref on_request(sub: Subscriber[A], n: U64)
  fun ref on_cancel(sub: Subscriber[A])
"""

# Main.pony
files['Main.pony'] = """actor Main
  new create(env: Env) => true
"""

# unicast.pony
files['unicast.pony'] = """use "collections"

class Unicast[A: Any #share] is SubscriberManager[A]
  let _pub: ManagedPublisher[A]
  var _sub: (Subscriber[A] | None) = None
  var _request: U64 = 0
  let _queue: List[A] = _queue.create()
  let _qbound: U64

  new create(pub: ManagedPublisher[A], qbound: U64 = U64.max_value()) =>
    _pub = pub
    _qbound = if qbound == 0 then 1 else qbound end

  fun min_request(): U64 => _request
  fun max_request(): U64 => _request
  fun queue_bound(): U64 => _qbound
  fun queue_size(): U64 => _queue.size().u64()
  fun subscriber_count(): U64 => if _sub is None then 0 else 1 end

  fun ref publish(a: A) =>
    try
      let sub = _sub as Subscriber[A]

      if _request > 0 then
        _request = _request - 1
        sub.on_next(a)
      else
        if _queue.size().u64() == _qbound then
          _queue.shift()?
        end

        _queue.push(a)
      end
    end

  fun ref on_complete() =>
    try
      let sub = _sub as Subscriber[A]
      sub.on_complete()
      _sub = None
      _request = 0
    end

    _queue.clear()

  fun ref on_error(e: ReactiveError) =>
    try
      let sub = _sub as Subscriber[A]
      sub.on_error(e)
      _sub = None
      _request = 0
    end

    _queue.clear()

  fun ref on_subscribe(sub: Subscriber[A]) =>
    if _sub is None then
      _sub = sub
      sub.on_subscribe(_Subscription[A](sub, _pub))
    elseif _sub is sub then
      _request = 0
      _queue.clear()

      sub.on_error(SubscribedAlready)
      sub.on_subscribe(_Subscription[A](sub, _pub))
    else
      let subscription = _Subscription[A](sub, _pub)
      subscription.cancel()
      sub.on_subscribe(consume subscription)
      sub.on_error(PublisherFull)
    end

  fun ref on_request(sub: Subscriber[A], n: U64) =>
    if sub is _sub then
      _request = _request + n

      while (_queue.size() > 0) and (_request > 0) do
        try
          sub.on_next(_queue.shift()?)
          _request = _request - 1
        end
      end
    end

  fun ref on_cancel(sub: Subscriber[A]) =>
    if sub is _sub then
      _sub = None
      _request = 0
      _queue.clear()
    end

class NoSubscription is Subscription
  fun ref request(n: U64) => None
  fun ref cancel() => None

class _Subscription[A: Any #share] is Subscription
  let _sub: Subscriber[A]
  let _pub: ManagedPublisher[A]
  var _cancelled: Bool = false

  new iso create(sub: Subscriber[A], pub: ManagedPublisher[A]) =>
    _sub = sub
    _pub = pub

  fun ref request(n: U64) =>
    if not _cancelled and (n > 0) then
      _pub.on_request(_sub, n)
    end

  fun ref cancel() =>
    if not _cancelled then
      _cancelled = true
      _pub.on_cancel(_sub)
    end
"""

# broadcast.pony - simplified version
files['broadcast.pony'] = """use "collections"

class Broadcast[A: Any #share] is SubscriberManager[A]
  let _pub: ManagedPublisher[A]
  let _map: MapIs[Subscriber[A], _SubscriberState] = _map.create()
  let _queue: List[A] = _queue.create()
  let _qbound: U64
  var _min_request: U64 = 0
  var _max_request: U64 = 0

  new create(pub: ManagedPublisher[A], qbound: U64 = U64.max_value()) =>
    _pub = pub
    _qbound = if qbound == 0 then 1 else qbound end

  fun min_request(): U64 => _min_request
  fun max_request(): U64 => _max_request
  fun queue_bound(): U64 => _qbound
  fun queue_size(): U64 => _queue.size().u64()
  fun subscriber_count(): U64 => _map.size().u64()

  fun ref publish(a: A) =>
    """
    Send data to all subscribers.
    """
    if _map.size() == 0 then
      return
    end

    if _max_request == 0 then
      if _queue.size().u64() == _qbound then
        _queue.shift()
      end

      _queue.push(a)
      return
    end

    if _min_request > 0 then
      _min_request = _min_request - 1
      _max_request = _max_request - 1

      for (sub, state) in _map.pairs() do
        state.request = state.request - 1
        sub.on_next(a)
      end

      return
    end

    if _queue.size().u64() == _qbound then
      _queue.shift()
      _queue.push(a)

      for (sub, state) in _map.pairs() do
        if state.request > 0 then
          state.request = state.request - 1
          sub.on_next(a)
        elseif state.queue_position > 0 then
          state.queue_position = state.queue_position - 1
        end
      end

      return
    end

    _queue.push(a)
    let pos = _queue.size().u64()

    for (sub, state) in _map.pairs() do
      if state.request > 0 then
        state.request = state.request - 1
        state.queue_position = pos
        sub.on_next(a)
      end
    end

  fun ref on_complete() =>
    for sub in _map.keys() do
      sub.on_complete()
    end
    _reset()

  fun ref on_error(e: ReactiveError) =>
    for sub in _map.keys() do
      sub.on_error(e)
    end
    _reset()

  fun ref _reset() =>
    _map.clear()
    _queue.clear()
    _min_request = 0
    _max_request = 0

  fun ref on_subscribe(sub: Subscriber[A]) =>
    let prev = _map(sub) = _SubscriberState

    if prev isnt None then
      sub.on_error(SubscribedAlready)
    end

    sub.on_subscribe(_Subscription[A](sub, _pub))
    _min_request = 0

  fun ref on_request(sub: Subscriber[A], n: U64) =>
    try
      let state = _map(sub)?
      var inc = n

      if (state.request == 0) and (state.queue_position < _queue.size().u64()) then
        var count = inc.min(_queue.size().u64() - state.queue_position)

        var node = _queue.index(state.queue_position.usize())?

        for i in Range[U64].till(0, count) do
          sub.on_next(node?)

          if node.has_next() then
            node = node.next() as ListNode[A]
          end
        end

        let adjust = state.queue_position == 0
        state.queue_position = state.queue_position + count
        inc = inc - count

        if adjust then _adjust_queue() end
      end

      if inc > 0 then
        let recalc = state.request == _min_request

        if (state.request + inc) < state.request then
          state.request = U64.max_value()
        else
          state.request = state.request + inc
        end

        _max_request = _max_request.max(state.request)
        if recalc then _find_min_request() end
      end
    end

  fun ref on_cancel(sub: Subscriber[A]) =>
    try
      (_, let state) = _map.remove(sub)?

      if
        (state.request == 0) and
        (state.queue_position == 0) and
        (_queue.size() > 0)
      then
        _adjust_queue()
      end
    end

  fun ref _find_min_request() =>
    _min_request = U64.max_value()

    for state in _map.values() do
      _min_request = _min_request.min(state.request)
    end

  fun ref _adjust_queue() =>
    var min_queue_position = U64.max_value()

    for state in _map.values() do
      min_queue_position = min_queue_position.min(state.queue_position)
    end

    if min_queue_position > 0 then
      for i in Range[U64].till(0, min_queue_position) do
        _queue.shift()?
      end

      for state in _map.values() do
        state.queue_position = state.queue_position - min_queue_position
      end
    end

class _Subscription[A: Any #share] is Subscription
  let _sub: Subscriber[A]
  let _pub: ManagedPublisher[A]
  var _cancelled: Bool = false

  new iso create(sub: Subscriber[A], pub: ManagedPublisher[A]) =>
    _sub = sub
    _pub = pub

  fun ref request(n: U64) =>
    if not _cancelled and (n > 0) then
      _pub.on_request(_sub, n)
    end

  fun ref cancel() =>
    if not _cancelled then
      _cancelled = true
      _pub.on_cancel(_sub)
    end

class _SubscriberState
  var request: U64 = 0
  var queue_position: U64 = 0

  fun ref clear() =>
    request = 0
    queue_position = 0
"""

# test.pony
files['test.pony'] = """use "pony_test"

actor Main is TestList
  new create(env: Env) => PonyTest(env, this)

  fun tag tests(test: PonyTest) =>
    test(_TestOne)

class _TestOne is UnitTest
  fun name(): String => "reactive_streams/One"

  fun tag apply(h: TestHelper) =>
    let pub = _TestPublisher(h)
    let sub = _TestSubscriber(h, pub)
    pub.test_one(sub)
    h.long_test(1_000_000_000)

actor _TestPublisher is ManagedPublisher[U64]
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

actor _TestSubscriber is Subscriber[U64]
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

  be test_one_2() =>
    _h.assert_eq[U64](_sum, 15)
    _h.complete(true)

be subscribe(s: Subscriber[U64]) =>
  _mgr.on_subscribe(s)

be on_request(s: Subscriber[U64], n: U64) =>
  _mgr.on_request(s, n)

be on_cancel(s: Subscriber[U64]) =>
  _mgr.on_cancel(s)

fun ref request(n: U64): U64 => 0
fun ref cancel(): U64 => 0
