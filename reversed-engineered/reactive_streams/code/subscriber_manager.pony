interface SubscriberManager[A: Any #share]
  fun min_request(): U64
  fun max_request(): U64
  fun queue_bound(): U64
  fun queue_size(): U64
  fun subscriber_count(): U64
  be publish(a: A)
  be on_complete()
  be on_error(e: ReactiveError)
  be on_subscribe(sub: Subscriber[A])
  be on_request(sub: Subscriber[A], n: U64)
  be on_cancel(sub: Subscriber[A])