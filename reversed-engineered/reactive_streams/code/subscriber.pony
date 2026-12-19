interface tag Subscriber[A: Any #share]
  be on_subscribe(s: Subscription iso)
  be on_next(a: A)
  be on_error(e: ReactiveError)
  be on_complete()