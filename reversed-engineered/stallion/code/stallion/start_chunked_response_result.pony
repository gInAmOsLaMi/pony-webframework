interface val StartChunkedResponseResult
  fun string(): String

primitive StreamingStarted is StartChunkedResponseResult
  """
  Chunked streaming response was successfully started.
  """
  fun string(): String => "StreamingStarted"

primitive AlreadyResponded is StartChunkedResponseResult
  """
  A response has already been started or completed for this request.
  """
  fun string(): String => "AlreadyResponded"

primitive ChunkedNotSupported is StartChunkedResponseResult
  """
  The request uses HTTP/1.0, which does not support chunked transfer encoding.
  
  Use `respond()` with a `ResponseBuilder`-constructed response instead.
  """
  fun string(): String => "ChunkedNotSupported"

primitive ConnectionClosed is StartChunkedResponseResult
  """
  The connection is closed or closing, so nothing more can be sent for this
  request.
  
  Nothing was started: a second `start_chunked_response()` on the same
  `Responder` returns `ConnectionClosed` again, and a later `send_chunk()`
  returns `None`.
  """
  fun string(): String => "ConnectionClosed"