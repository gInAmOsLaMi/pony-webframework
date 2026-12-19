primitive BodyNotNeeded
  """
  Returned by `RequestHandler.start_streaming()` when streaming cannot
  begin — either because the request is HEAD (the framework already sent
  a headers-only response) or because `respond()` was already called.
  """