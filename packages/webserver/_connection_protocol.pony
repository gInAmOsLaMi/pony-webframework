use http = "http"

trait tag _ConnectionProtocol
  """
  Protocol behaviors that `RequestHandler` sends to `_Connection`.

  Package-private — users interact with `RequestHandler`, not this interface.
  """
  be _handler_respond(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None),
    body: ByteSeq)

  be _handler_start_streaming(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None))

  be _handler_send_chunk(token: U64, data: ByteSeq)

  be _handler_finish(token: U64)

  be _handler_start_producer(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None),
    producer: StreamingProducer iso)

  be _handler_abort(token: U64)
