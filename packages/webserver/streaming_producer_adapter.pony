use http = "http"

// StreamingProducerAdapter bridges a StreamingProducer actor to a
// RequestHandler, owning backpressure and driving completion / abort.
//
// Package-private: created and owned by _Connection. Not part of the public
// handler-facing API.
//
// The adapter implements StreamingDeliver so the producer can call
// chunk/done/failed directly on it. It requests chunks from the producer and
// forwards them to the handler's Responder via
// _conn._handler_send_chunk(token, data).
//
// Backpressure uses a counting window (window = 4): up to 4 chunks may be in
// flight (sent but not yet acknowledged via on_chunk_sent). When an
// acknowledgement arrives, the next chunk is requested. This avoids stalling
// on a single lost on_chunk_sent callback (the callback can be lost when a
// close races with delivery - see
// packages/http/http_server_lifecycle_event_receiver.pony:117-129).
//
// TCP backpressure (HandlerReceiver.throttled()/unthrottled(),
// packages/webserver/handler_receiver.pony:12-21) pauses and resumes chunk
// requests via pause()/resume() on the producer.
//
// On deliver.done(), the adapter calls _conn._handler_finish(token) which
// sends the terminal chunk and runs response interceptors
// (packages/webserver/_connection.pony:326 ->
// packages/http/responder.pony:186).
//
// On deliver.failed(reason) or connection close, the adapter disposes itself
// (dropping the producer) and the connection is closed - a 504 cannot be sent
// mid-stream (packages/webserver/_connection.pony:373-387).

actor StreamingProducerAdapter is StreamingDeliver
  """
  Adapter actor for one streaming response.

  Created by _Connection when RequestHandler.start_streaming_producer()
  returns StreamingStarted. Owns the producer for the lifetime of the stream
  and is disposed when the connection closes, the stream completes, or the
  stream aborts.
  """
  let _producer: StreamingProducer tag
  let _conn: _ConnectionProtocol tag
  var _token: U64
  var _paused: Bool = false
  var _finished: Bool = false
  var _chunks_sent: U64 = 0
  var _chunks_acked: U64 = 0
  var _window_size: U64 = 4

  new create(
    producer: StreamingProducer tag,
    conn: _ConnectionProtocol tag,
    token: U64)
  =>
    """
    Create the adapter, taking a reference to the producer.

    Immediately requests the first chunk via _next().
    """
    _producer = producer
    _conn = conn
    _token = token
    _next()

  be chunk(data: ByteSeq) =>
    """
    Receive one chunk of body data from the producer.

    Forwards it to the connection's Responder. Only the first chunk after
    finish/fail is accepted; late chunks are ignored.
    """
    if _finished then return end
    _chunks_sent = _chunks_sent + 1
    _conn._handler_send_chunk(_token, data)

  be done() =>
    """
    Producer finished normally.

    Sends the terminal chunk via _conn._handler_finish(token) and marks the
    stream finished. No further chunks are accepted.
    """
    if _finished then return end
    _finished = true
    _conn._handler_finish(_token)

  be failed(reason: String) =>
    """
    Producer failed mid-stream.

    Abort the stream via _handler_abort, which disposes the adapter (and thus
    the producer) and closes the connection. Partial chunks already sent
    remain on the wire. A 504 cannot be sent mid-stream, so close is the
    correct response (packages/webserver/_connection.pony:373-387).
    """
    if _finished then return end
    _finished = true
    _conn._handler_abort(_token)

  be throttled() =>
    """
    TCP send buffer full. Pause chunk production.
    """
    _paused = true
    _producer.pause()

  be unthrottled() =>
    """
    TCP send buffer drained. Resume chunk production.
    """
    _paused = false
    _producer.resume()
    _next()

  be dispose() =>
    """
    Connection closed or stream aborted. Stop the producer and clean up.

    Dropping our reference to the producer lets it be garbage collected when
    no other references remain.
    """
    _finished = true
    _producer.dispose()

  be _next() =>
    """
    Request the next chunk from the producer if allowed.

    Allowed when: not paused, not finished, and below the send window
    (chunks_sent - chunks_acked < window_size).
    """
    if _paused then return end
    if _finished then return end
    if (_chunks_sent - _chunks_acked) >= _window_size then return end
    _producer.next_chunk(this)

  be _on_chunk_sent(token: http.ChunkSendToken) =>
    """
    A chunk's bytes reached the OS. Acknowledge it and request the next chunk.

    The token identifies the chunk but is not needed for correlation: with a
    counting window, any acknowledgement means one outstanding chunk has been
    delivered, so we simply increment the ack count and try to send more.
    """
    if _finished then return end
    _chunks_acked = _chunks_acked + 1
    _next()
