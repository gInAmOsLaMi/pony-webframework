interface tag ServerNotify
  """
  Lifecycle event receiver for `Server`. All behaviors have default no-op
  implementations — override only what you need.
  """
  be listening(server: Server, host: String, service: String) =>
    None

  be listen_failed(server: Server, reason: String) =>
    None

  be connection_failed(server: Server, reason: String) =>
    None

  be closed(server: Server) =>
    None