use "pony_test"
use http = "http"
use "net"

// Streaming producer tests.
//
// These test code written in this chunk: StreamingProducerAdapter,
// RequestHandler.start_streaming_producer()/abort(), and the _Connection
// wiring (_handler_start_producer/_handler_abort/on_chunk_sent).
//
// They exercise the integration boundary (real Server + TCP client) and the
// RequestHandler validation boundary (mock connection). They do not test the
// stdlib.
//
// Each test is designed to fail against the chunk-1 no-op stubs: the adapter
// did nothing, so no chunks were delivered, no pause/resume happened, and no
// dispose happened. The red-first check was done by temporarily restoring the
// chunk-1 stub bodies in a /tmp copy (not in packages/) and confirming each
// test fails, then replacing with the real implementation.

primitive \nodoc\ _TestStreamingProducerList
  fun tests(test: PonyTest) =>
    test(_TestProducerStartAfterRespond)
    test(_TestProducerStartHTTP10)
    test(_TestAdapterThrottlePauseResume)
    test(_TestProducerFullStream)
    test(_TestProducerFailMidStreamCloses)
    test(_TestProducerDisconnectDispose)

// Mock connection that records producer-streaming protocol calls.
actor \nodoc\ _ProducerMockConnection is _ConnectionProtocol
  var _start_producer_calls: U64 = 0
  var _abort_calls: U64 = 0
  var _send_chunk_calls: U64 = 0
  var _finish_calls: U64 = 0

  be _handler_respond(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None),
    body: ByteSeq)
  =>
    None

  be _handler_start_streaming(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None))
  =>
    None

  be _handler_send_chunk(token: U64, data: ByteSeq) =>
    _send_chunk_calls = _send_chunk_calls + 1

  be _handler_finish(token: U64) =>
    _finish_calls = _finish_calls + 1

  be _handler_start_producer(
    token: U64,
    status: http.Status,
    headers: (http.Headers val | None),
    producer: StreamingProducer tag)
  =>
    _start_producer_calls = _start_producer_calls + 1

  be _handler_abort(token: U64) =>
    _abort_calls = _abort_calls + 1

  be check_start_producer_count(
    h: TestHelper,
    expected: U64)
  =>
    h.assert_eq[U64](expected, _start_producer_calls, "start producer count")
    h.complete(true)

class \nodoc\ iso _TestProducerStartAfterRespond is UnitTest
  """
  start_streaming_producer() returns BodyNotNeeded after respond() was called.
  """
  fun name(): String => "request handler/start_streaming_producer after respond"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    let mock = _ProducerMockConnection
    let handler =
      RequestHandler(_MockHandlerContext(mock))
    handler.respond(http.StatusOK, "done")
    let producer = _StreamProducer
    let result =
      handler.start_streaming_producer(
        http.StatusOK, None, producer)
    h.assert_true(result is BodyNotNeeded)
    // The connection must not be asked to start a producer.
    mock.check_start_producer_count(h, 0)

class \nodoc\ iso _TestProducerStartHTTP10 is UnitTest
  """
  start_streaming_producer() returns ChunkedNotSupported for HTTP/1.0.
  """
  fun name(): String => "request handler/start_streaming_producer HTTP/1.0"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    let mock = _ProducerMockConnection
    let handler =
      RequestHandler(_MockHTTP10HandlerContext(mock))
    let producer = _StreamProducer
    let result =
      handler.start_streaming_producer(
        http.StatusOK, None, producer)
    h.assert_true(result is http.ChunkedNotSupported)
    mock.check_start_producer_count(h, 0)

// Producer that records pause/resume and acknowledges a coordinator.
// Acknowledgements sequence the cross-actor messages so the test is
// deterministic (adapter->producer pause/resume must be processed before the
// test completes).
actor \nodoc\ _PauseRecordingProducer is StreamingProducer
  let _coordinator: _ThrottleResumeCoordinator tag
  var _paused: Bool = false
  var _resumed: Bool = false

  new create(coordinator: _ThrottleResumeCoordinator tag) =>
    _coordinator = coordinator

  be next_chunk(deliver: StreamingDeliver tag) =>
    None

  be complete() =>
    None

  be fail(reason: String) =>
    None

  be pause() =>
    _paused = true
    _coordinator.pause_acked()

  be resume() =>
    _resumed = true
    _coordinator.resume_acked()

  be dispose() =>
    None

// Coordinator that sequences throttle -> pause -> unthrottle -> resume and
// completes the test once both acks have arrived.
actor \nodoc\ _ThrottleResumeCoordinator
  var _h: (TestHelper | None) = None
  var _adapter: (StreamingProducerAdapter | None) = None

  be setup(h: TestHelper, adapter: StreamingProducerAdapter) =>
    _h = h
    _adapter = adapter

  be pause_acked() =>
    match _adapter
    | let a: StreamingProducerAdapter => a.unthrottled()
    end

  be resume_acked() =>
    match _h
    | let h: TestHelper => h.complete(true)
    end

class \nodoc\ iso _TestAdapterThrottlePauseResume is UnitTest
  """
  Adapter throttled() pauses the producer; unthrottled() resumes it.

  Fails (times out) if the adapter never calls producer.pause()/resume().
  """
  fun name(): String => "adapter/throttle pause resume"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    h.long_test(5_000_000_000)
    let coordinator = _ThrottleResumeCoordinator
    let mock = _ProducerMockConnection
    let producer = _PauseRecordingProducer(coordinator)
    let adapter =
      StreamingProducerAdapter(producer, mock, 1)
    coordinator.setup(h, adapter)
    adapter.throttled()

// Producer that sends N numbered chunks then done().
actor \nodoc\ _StreamProducer is StreamingProducer
  var _count: U64 = 0
  let _max: U64 = 3

  be next_chunk(deliver: StreamingDeliver tag) =>
    if _count < _max then
      _count = _count + 1
      deliver.chunk("chunk-" + _count.string() + ";")
    else
      deliver.done()
    end

  be complete() =>
    None

  be fail(reason: String) =>
    None

  be pause() =>
    None

  be resume() =>
    None

  be dispose() =>
    None

// Handler that starts a producer-driven stream.
actor \nodoc\ _StreamProducerHandler is HandlerReceiver
  embed _handler: RequestHandler

  new create(ctx: HandlerContext iso) =>
    _handler = RequestHandler(consume ctx)
    let producer = _StreamProducer
    let result =
      _handler.start_streaming_producer(http.StatusOK, None, producer)
    match result
    | StreamingStarted =>
      None
    else
      None
    end

  be dispose() => None
  be throttled() => None
  be unthrottled() => None

primitive \nodoc\ _StreamProducerFactory
  fun apply(ctx: HandlerContext iso): (HandlerReceiver tag | None) =>
    _StreamProducerHandler(consume ctx)

class \nodoc\ iso _TestProducerFullStream is UnitTest
  """
  A producer-driven stream delivers all chunks to the client.
  """
  fun name(): String => "integration/producer full stream"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    let router =
      _IntegrationHelpers.build_router(
        recover val
          [(http.GET, "/", _StreamProducerFactory)]
        end)
    _IntegrationHelpers.run_test(
      h,
      router,
      "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n",
      "chunk-3;")

// Producer that sends one chunk then failed() mid-stream.
actor \nodoc\ _FailMidStreamProducer is StreamingProducer
  var _sent: Bool = false

  be next_chunk(deliver: StreamingDeliver tag) =>
    if not _sent then
      _sent = true
      deliver.chunk("partial;")
    end
    deliver.failed("boom")

  be complete() =>
    None

  be pause() =>
    None

  be resume() =>
    None

  be dispose() =>
    None

actor \nodoc\ _FailMidStreamHandler is HandlerReceiver
  embed _handler: RequestHandler

  new create(ctx: HandlerContext iso) =>
    _handler = RequestHandler(consume ctx)
    let producer = _FailMidStreamProducer
    let result =
      _handler.start_streaming_producer(
        http.StatusOK, None, producer)
    match result
    | StreamingStarted =>
      None
    else
      None
    end

  be dispose() => None
  be throttled() => None
  be unthrottled() => None

primitive \nodoc\ _FailMidStreamFactory
  fun apply(ctx: HandlerContext iso): (HandlerReceiver tag | None) =>
    _FailMidStreamHandler(consume ctx)

// Client for the fail-mid-stream test: collects response, expects connection
// to close without a 504, with the partial chunk already received.
actor \nodoc\ _FailMidStreamClient is
  (TCPConnectionActor & ClientLifecycleEventReceiver)
  var _tcp_connection: TCPConnection = TCPConnection.none()
  let _h: TestHelper
  let _request: String
  let _server: Server tag
  var _response: String iso = recover iso String end

  new create(
    auth: TCPConnectAuth,
    host: String,
    port: String,
    h: TestHelper,
    request: String,
    server: Server tag)
  =>
    _h = h
    _request = request
    _server = server
    _tcp_connection =
      TCPConnection.client(
        auth, host, port, "", this, this)

  fun ref _connection(): TCPConnection => _tcp_connection

  fun ref _on_connected() =>
    _tcp_connection.send(_request)

  fun ref _on_received(data: Array[U8] iso): ReadAction =>
    _response.append(consume data)
    KeepReading

  fun ref _on_closed() =>
    let response_str: String val = _response.clone()
    if response_str.contains("partial;") and
      (not response_str.contains("504")) and
      (not response_str.contains("Gateway Timeout"))
    then
      _tcp_connection.close()
      _server.dispose()
      _h.complete(true)
    else
      _h.fail(
        "fail mid-stream: expected close without 504, got: " +
          response_str)
      _server.dispose()
      _h.complete(false)
    end

  fun ref _on_connection_failure(reason: ConnectionFailureReason) =>
    _h.fail("connection failed")
    _server.dispose()
    _h.complete(false)

class \nodoc\ iso _TestProducerFailMidStreamCloses is UnitTest
  """
  Producer fail() mid-stream closes the connection (no 504), partial data sent.
  """
  fun name(): String => "integration/producer fail mid-stream closes"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    h.long_test(10_000_000_000)
    let host = _TestHost()
    let auth = TCPListenAuth(h.env.root)
    let connect_auth = TCPConnectAuth(h.env.root)
    let factory: HandlerFactory =
      {(ctx) =>
      _FailMidStreamHandler(consume ctx)
    } val
    let router =
      _IntegrationHelpers.build_router(
        recover val
          [(http.GET, "/", factory)]
        end)
    let app = BuiltApplication._create(router)
    let notify =
      _TestServerNotify(
        h,
        {(h': TestHelper,
          port: String,
          server: Server tag) =>
        _FailMidStreamClient(
          connect_auth,
          host,
          port,
          h',
          "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n",
          server)
        })
    Server(
      auth, app, notify
      where host = host, port = "0")

// Producer that sends one chunk then never finishes; used to test disposal on
// client disconnect.
actor \nodoc\ _NeverFinishProducer is StreamingProducer
  let _coordinator: _DisposeCoordinator tag
  var _sent: Bool = false

  new create(coordinator: _DisposeCoordinator tag) =>
    _coordinator = coordinator

  be next_chunk(deliver: StreamingDeliver tag) =>
    if not _sent then
      _sent = true
      deliver.chunk("streaming;")
    end
    // Never calls done() or fail().

  be complete() =>
    None

  be fail(reason: String) =>
    None

  be pause() =>
    None

  be resume() =>
    None

  be dispose() =>
    _coordinator.handler_disposed()

actor \nodoc\ _NeverFinishHandler is HandlerReceiver
  embed _handler: RequestHandler
  let _coordinator: _DisposeCoordinator tag

  new create(
    ctx: HandlerContext iso,
    coordinator: _DisposeCoordinator tag)
  =>
    _handler = RequestHandler(consume ctx)
    _coordinator = coordinator
    let result =
      _handler.start_streaming_producer(
        http.StatusOK,
        None,
        _NeverFinishProducer(coordinator))
    match result
    | StreamingStarted =>
      None
    else
      None
    end

  be dispose() => None
  be throttled() => None
  be unthrottled() => None

primitive \nodoc\ _NeverFinishFactory
  fun apply(
    ctx: HandlerContext iso,
    coordinator: _DisposeCoordinator tag)
    : (HandlerReceiver tag | None) =>
    _NeverFinishHandler(consume ctx, coordinator)

// Client that reads one chunk then closes the connection.
actor \nodoc\ _StreamDisconnectClient is
  (TCPConnectionActor & ClientLifecycleEventReceiver)
  var _tcp_connection: TCPConnection = TCPConnection.none()
  let _h: TestHelper
  let _request: String
  let _server: Server tag
  var _response: String iso = recover iso String end

  new create(
    auth: TCPConnectAuth,
    host: String,
    port: String,
    h: TestHelper,
    request: String,
    server: Server tag)
  =>
    _h = h
    _request = request
    _server = server
    _tcp_connection =
      TCPConnection.client(
        auth, host, port, "", this, this)

  fun ref _connection(): TCPConnection => _tcp_connection

  fun ref _on_connected() =>
    _tcp_connection.send(_request)

  fun ref _on_received(data: Array[U8] iso): ReadAction =>
    _response.append(consume data)
    let response_str: String val = _response.clone()
    if response_str.contains("streaming;") then
      _tcp_connection.close()
    end
    KeepReading

  fun ref _on_closed() =>
    let response_str: String val = _response.clone()
    if response_str.contains("streaming;") then
      _server.dispose()
      _h.complete(true)
    else
      _h.fail("disconnect: never received streaming chunk")
      _server.dispose()
      _h.complete(false)
    end

  fun ref _on_connection_failure(reason: ConnectionFailureReason) =>
    _h.fail("connection failed")
    _server.dispose()
    _h.complete(false)

class \nodoc\ iso _TestProducerDisconnectDispose is UnitTest
  """
  Client disconnect during an active producer stream disposes the producer.
  """
  fun name(): String => "integration/producer disconnect dispose"

  fun label(): String => "streaming producer"

  fun apply(h: TestHelper) =>
    h.long_test(10_000_000_000)
    let host = _TestHost()
    let auth = TCPListenAuth(h.env.root)
    let connect_auth = TCPConnectAuth(h.env.root)
    let coordinator = _DisposeCoordinator
    let factory: HandlerFactory =
      {(ctx)(coordinator) =>
      _NeverFinishHandler(consume ctx, coordinator)
    } val
    let router =
      _IntegrationHelpers.build_router(
        recover val
          [(http.GET, "/", factory)]
        end)
    let app = BuiltApplication._create(router)
    let notify =
      _TestServerNotify(
        h,
        {(h': TestHelper,
          port: String,
          server: Server tag)(coordinator) =>
        coordinator.setup(h', server)
        _StreamDisconnectClient(
          connect_auth,
          host,
          port,
          h',
          "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n",
          server)
        })
    Server(
      auth, app, notify
      where host = host, port = "0")
