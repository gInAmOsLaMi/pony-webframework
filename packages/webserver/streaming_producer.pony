use http = "http"

// Streaming producer contract - handler-facing API for streamed responses.
//
// This is a COMPILING STUB for chunk 1. The docstring states the contract;
// bodies are None or minimal honest placeholders. Real wiring lands in chunk 2.
//
// Design decisions are grounded in:
// packages/http/responder.pony:149 send_chunk + ChunkSendToken
// packages/http/chunk_send_token.pony:1 ChunkSendToken equality on id
// packages/http/_response_queue.pony:20 backpressure via throttle/unthrottle
// packages/http/http_server_lifecycle_event_receiver.pony:106 on_chunk_sent
// packages/webserver/_connection.pony:326 _handler_finish -> finish_response
// packages/webserver/_file_streamer.pony:41 pause/resume backpressure model
// packages/webserver/handler_receiver.pony:12 throttled()/unthrottled()
// packages/webserver/STREAMING.md full design

interface StreamingProducer
  """
  Handler-facing streaming producer contract.

  A StreamingProducer produces chunks of response body data over time. The
  framework drives it through a StreamingProducerAdapter which requests one
  chunk at a time via next_chunk(deliver), receives chunks via
  deliver.chunk(data), and is told to stop via deliver.done() (success) or
  deliver.failed(reason) (error).
  """
  be next_chunk(deliver: StreamingDeliver tag) =>
    None

  be complete() =>
    None

  be fail(reason: String) =>
    None
