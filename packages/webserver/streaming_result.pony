use http = "http"

// Result of RequestHandler.start_streaming_producer(): streaming started, or
// the reason it did not - HTTP/1.0 does not support chunked transfer encoding,
// a response was already started or completed, or the connection is closed or
// closing.
//
// StreamingStarted and BodyNotNeeded already exist in this package
// (streaming_started.pony, body_not_needed.pony); http.ChunkedNotSupported
// and http.ConnectionClosed come from the HTTP layer
// (packages/http/_start_chunked_response_result.pony).
//
// This is a COMPILING STUB for chunk 1.
type StreamingResult is
  (
    StreamingStarted
  | http.ChunkedNotSupported
  | BodyNotNeeded
  | http.ConnectionClosed
  )
