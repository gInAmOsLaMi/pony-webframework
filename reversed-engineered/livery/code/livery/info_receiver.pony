interface tag InfoReceiver
  """
  A sendable handle to a connection's message-inbox.

  External actors call `info(message)` to push a value that arrives at
  `LiveView.handle_info`. `tag` capability: shareable across actors, cannot
  touch connection state — only enqueue a message. Obtain via `Socket.self()`.
  """
  be info(message: Any val)
    """
    Deliver `message` to the associated LiveView's `handle_info`. It is
    dropped silently if the view has not mounted yet.
    """