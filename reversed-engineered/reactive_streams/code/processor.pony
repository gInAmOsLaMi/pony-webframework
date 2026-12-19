interface tag Processor[A: Any #share, B: Any #share] is
  (Subscriber[A] & Publisher[B])