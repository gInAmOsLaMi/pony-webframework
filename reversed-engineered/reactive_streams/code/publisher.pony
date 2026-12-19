interface tag Publisher[A: Any #share]
  be subscribe(s: Subscriber[A])