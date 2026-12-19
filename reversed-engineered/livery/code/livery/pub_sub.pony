use collections = "collections"

actor PubSub
  """
  Topic-based fan-out to LiveView connections.

  One `PubSub` is shared by all connections (created once and passed to
  `Listener`). A view subscribes via `Socket.subscribe(topic)`; external actors
  publish via `publish(topic, message)`, which sends `info(message)` to every
  current subscriber. Because `info` is a behavior, delivery is asynchronous and
  ordered only per-connection, not globally.

  Subscribers are stored as `InfoReceiver tag`, so the actor is addressable but
  its state is never touched from here — a dead/stale receiver just has `info`
  dropped by the runtime.
  """
  let _topics: collections.Map[String, collections.SetIs[InfoReceiver tag]]

  new create() =>
    _topics = collections.Map[String, collections.SetIs[InfoReceiver tag]]

  be subscribe(topic: String, subscriber: InfoReceiver tag) =>
    """
    Add `subscriber` to `topic`. Idempotent (`SetIs` dedupes).

    Race note: `subscribe` and `publish` are separate behaviors. A `publish`
    processed before a `subscribe` will not reach that subscriber. This is the
    usual at-most-once Pub/Sub semantics; there is no buffering.
    """
    let subs =
      try
        _topics(topic)?
      else
        let s = collections.SetIs[InfoReceiver tag]
        _topics(topic) = s
        s
      end
    subs.set(subscriber)

  be unsubscribe(topic: String, subscriber: InfoReceiver tag) =>
    """
    Remove `subscriber` from one topic, pruning the topic entry when it empties.

    FIX vs upstream: upstream leaves an empty `SetIs` under the topic key
    forever, so a long-lived server that sees many distinct one-off topics grows
    `_topics` without bound. Deleting the entry when empty keeps the map size
    proportional to topics that actually have subscribers.
    """
    try
      let subs = _topics(topic)?
      subs.unset(subscriber)
      if subs.size() == 0 then
        try _topics.remove(topic)? end
      end
    end

  be unsubscribe_all(subscriber: InfoReceiver tag) =>
    """
    Remove `subscriber` from every topic — called by `_Connection.on_closed`.

    FIX vs upstream: also prunes now-empty topics. We must collect keys to delete
    first (rather than mutate `_topics` while iterating `values()`), because
    removing a map entry during its own value-iterator is unsafe.
    """
    let empty = Array[String]
    for (topic, subs) in _topics.pairs() do
      subs.unset(subscriber)
      if subs.size() == 0 then
        empty.push(topic)
      end
    end
    for t in empty.values() do
      try _topics.remove(t)? end
    end

  be publish(topic: String, message: Any val) =>
    """
    Send `message` to all subscribers of `topic`. `message` must be `sendable`
    (`Any val`); the compiler enforces this.
    """
    try
      for subscriber in _topics(topic)?.values() do
        subscriber.info(message)
      end
    end