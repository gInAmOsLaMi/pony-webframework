use "collections"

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
    if _map.size() == 0 then return end
    if _max_request == 0 then
      if _queue.size().u64() == _qbound then _queue.shift() end
      _queue.push(a)
    elseif _min_request > 0 then
      _min_request = _min_request - 1
      _max_request = _max_request - 1
      for (sub, state) in _map.pairs() do
        state.request = state.request - 1
        sub.on_next(a)
      end
    elseif _queue.size().u64() == _qbound then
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
    else
      _queue.push(a)
      let pos = _queue.size().u64()
      for (sub, state) in _map.pairs() do
        if state.request > 0 then
          state.request = state.request - 1
          state.queue_position = pos
          sub.on_next(a)
        end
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
    sub.on_subscribe(_BroadcastSubscription[A](sub, _pub))
    _min_request = 0

  fun ref on_request(sub: Subscriber[A], n: U64) =>
    try
      let state = _map(sub)?
      var inc = n
      if (state.request == 0) and (state.queue_position < _queue.size().u64()) then
        var count = inc.min(_queue.size().u64() - state.queue_position)
        var node = _queue.index(state.queue_position.usize())?
        for i in Range[U64].till(0, count) do
          sub.on_next(node()?)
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
      if (state.request == 0) and (state.queue_position == 0) and (_queue.size() > 0) then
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

class _SubscriberState
  var request: U64 = 0
  var queue_position: U64 = 0

  fun ref clear() =>
    request = 0
    queue_position = 0