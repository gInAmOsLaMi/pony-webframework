use http = "http"

// Delivery handle handed to a StreamingProducer by the adapter.
//
// This is a COMPILING STUB for chunk 1. Bodies are None or minimal honest
// placeholders. Real wiring lands in chunk 2.
//
// Design decisions are grounded in:
// packages/http/responder.pony:149 Responder.send_chunk
// packages/webserver/_connection.pony:326 _handler_finish -> finish_response
// packages/webserver/handler_receiver.pony:12 throttled()/unthrottled()
// packages/webserver/STREAMING.md full design

interface tag StreamingDeliver
  """
  Deliver one chunk of body data to the response stream.

  The data is wrapped in chunked transfer encoding and queued via
  Responder.send_chunk() (packages/http/responder.pony:149).
  """
  be chunk(data: ByteSeq) =>
    None

  be done() =>
    None

  be failed(reason: String) =>
    None

  be pause() =>
    None

  be resume() =>
    None
