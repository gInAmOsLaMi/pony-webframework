interface SubscriberManager[A: Any #share]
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