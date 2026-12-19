trait tag ManagedPublisher[A: Any #share] is Publisher[A]
  be subscribe(s: Subscriber[A])
  be on_request(s: Subscriber[A], n: U64)
  be on_cancel(s: Subscriber[A])