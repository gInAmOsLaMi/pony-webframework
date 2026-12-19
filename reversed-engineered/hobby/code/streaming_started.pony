primitive StreamingStarted
  """
  Returned by `RequestHandler.start_streaming()` when chunked streaming
  begins successfully. Call `send_chunk()` to send data, then `finish()`
  to complete the stream.
  """