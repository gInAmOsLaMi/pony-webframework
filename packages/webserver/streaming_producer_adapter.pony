use http = "http"

// StreamingProducerAdapter - compiles-as-stub.
//
// Bridges a StreamingProducer actor to a RequestHandler, owning backpressure
// via ChunkSendToken/on_chunk_sent windowing and driving completion / abort
// through RequestHandler.finish() / connection close.
//
// Package-private: created and owned by _Connection. Not part of the public
// handler-facing API.
//
// This is a COMPILING STUB for chunk 1. The constructor stores the producer,
// the connection protocol handle, and the request token; all behavior bodies
// are honest placeholders. Real wiring lands in chunk 2.
//
// Contract (chunk 2):
// created by _Connection when start_streaming_producer() succeeds, lives for
// the duration of one stream;
// requests chunks from the producer, forwards them to the handler's Responder
// via _conn._handler_send_chunk(token, data);
// pauses on throttled(), resumes on unthrottled()
// (packages/webserver/handler_receiver.pony:12-21);
// calls _conn._handler_finish(token) on deliver.done()
// (packages/webserver/_connection.pony:326 ->
// packages/http/responder.pony:186);
// closes the connection on deliver.failed(reason) (can't send 504 mid-stream
// - packages/webserver/_connection.pony:373-387).
//
// See packages/webserver/STREAMING.md sections 3-5.

actor StreamingProducerAdapter
  """
  Adapter actor for one streaming response.

  Created by _Connection when RequestHandler.start_streaming_producer()
  returns StreamingStarted. Owns the producer for the lifetime of the stream
  and is disposed when the connection closes or the handler is dropped.
  """
  let _producer: StreamingProducer iso
  let _conn: _ConnectionProtocol tag
  var _token: U64
  var _paused: Bool = false

  new create(
    producer: StreamingProducer iso,
    conn: _ConnectionProtocol tag,
    token: U64)
  =>
    """
    Create the adapter, taking ownership of the producer.

    Chunk 2: immediately request the first chunk via _next().
    """
    _producer = consume producer
    _conn = conn
    _token = token

  // Chunk 2: self-directed request for the next chunk.
  be _next() =>
    None

  // Chunk 2: callback when a chunk's bytes reached the OS; request next chunk.
  be _on_chunk_sent(token: http.ChunkSendToken) =>
    None

  // Chunk 2: TCP backpressure - pause the producer.
  be throttled() =>
    _paused = true

  // Chunk 2: backpressure released - resume the producer.
  be unthrottled() =>
    _paused = false

  // Chunk 2: connection closed or handler dropped - stop the producer.
  be dispose() =>
    None
