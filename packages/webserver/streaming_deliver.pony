use http = "http"

// Delivery handle handed to a StreamingProducer by the adapter.
//
// The producer calls exactly one of chunk/done/failed per next_chunk request.
// chunk delivers body data; done signals successful completion; failed
// signals an error mid-stream. The adapter is a StreamingDeliver, so the
// producer calls these behaviors directly on the adapter actor.
//
// Design decisions are grounded in:
// packages/http/responder.pony:149 Responder.send_chunk
// packages/webserver/_connection.pony:326 _handler_finish -> finish_response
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
