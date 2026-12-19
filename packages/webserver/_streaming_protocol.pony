use http = "http"

// _StreamingProtocol - protocol behaviors for streaming producers.
//
// Package-private trait declaring the producer-oriented handler->connection
// behaviors. _Connection implements this trait (in addition to
// _ConnectionProtocol); RequestHandler calls through _ConnectionProtocol so
// the behaviors must be present on that trait too
// (packages/webserver/_connection_protocol.pony).
//
// See packages/webserver/STREAMING.md section 3.

trait tag _StreamingProtocol
  /*
  Begin a producer-driven streaming response.

  token is the request token; status/headers open the stream; producer is
  the actor that will produce chunks. The connection creates a
  StreamingProducerAdapter and hands the producer to it.

  Validates state/token like _handler_start_streaming
  (_connection.pony:273), then delegates to the adapter actor.
  */
  be _handler_start_producer(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None),
    producer: StreamingProducer tag)

  /*
  Abort an in-progress producer stream.

  Disposes the adapter (which drops the producer) and closes the connection;
  partial chunks already sent remain on the wire.
  */
  be _handler_abort(token: U64)
