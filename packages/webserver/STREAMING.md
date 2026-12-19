# Streaming Responses - Design Document (fleet Phase-3, chunk 1)

Scope: handler-facing API for streamed responses (start stream, push chunks
over time via actor-driven producers, backpressure via the existing
chunk-send-token pattern, completion, abort/error paths).

This is a DESIGN + compiling skeleton chunk. No full implementation, no full
test suite; those are later chunks.

## 1. Existing architecture (citations)

### HTTP layer - `packages/http/`

- `Responder` (`packages/http/responder.pony:8`): one `Responder` per request,
  delivered via `HTTPServerLifecycleEventReceiver.on_request()` /
  `on_request_complete()`. Two modes: complete `respond()` (ByteSeq already
  serialized) and streaming `start_chunked_response()` / `send_chunk()` /
  `finish_response()`. State machine `_ResponderState`:
  `_ResponderNotResponded | _ResponderStreaming | _ResponderComplete`.
- `start_chunked_response()` (`responder.pony:94`): sends status line +
  headers immediately, adding `Transfer-Encoding: chunked` automatically via
  `_ResponseSerializer` (`responder.pony:138`). Returns `StartChunkedResponseResult`
  (`_start_chunked_response_result.pony:35`): `StreamingStarted`,
  `AlreadyResponded`, `ChunkedNotSupported` (HTTP/1.0), `ConnectionClosed`.
- `send_chunk()` (`responder.pony:149`): wraps data via `_ChunkedEncoder.chunk()`
  (`packages/http/_chunked_encoder.pony:14`) -> chunked wire format
  `{hex-size}\r\n{data}\r\n`; mints a `ChunkSendToken` via
  `_queue.create_chunk_token()` (`_response_queue.pony:64`) and submits data +
  token to `_ResponseQueue.send_data(_id, consume chunk, token)`.
- `finish_response()` (`responder.pony:186`): sends `_ChunkedEncoder.final_chunk()`
  (`_chunked_encoder.pony:37` = `0\r\n\r\n`), transitions state to Complete,
  calls `_queue.finish(_id)`.
- `ChunkSendToken` (`packages/http/chunk_send_token.pony:1`): structural
  equality on `id: U64` scoped per connection. `HTTPServerLifecycleEventReceiver.on_chunk_sent(token)` (`packages/http/http_server_lifecycle_event_receiver.pony:106`)
  fires when bytes reached the OS - may fire during `send_chunk()` itself, may
  be lost if close is reported first. User chunks only; internal sends
  (headers/terminal/error) do NOT fire it.
- `_ResponseQueue` (`packages/http/_response_queue.pony:20`): buffers pipelined
  responses, flushes in registration order. `send_data(id, data, token)` sends
  immediately when head + not throttled, else buffers. `finish(id)` marks done
  and drives `_pump_head`. `throttle()` / `unthrottle()` gate flushing. `close()`
  tears down entries; subsequent ops report `_QueueEntryGone`. One `_notify:
  _ResponseQueueNotify ref` callback (`_flush_data(data, token)`,
  `_response_complete(keep_alive)`).

### Webserver layer - `packages/webserver/`

- `RequestHandler` (`packages/webserver/request_handler.pony:4`): handler's
  interface to the connection; embeds in a handler actor or used inline.
  Methods: `respond(status, body)`, `respond_with_headers(...)`,
  `start_streaming(status, headers?)` -> `(StreamingStarted |
  http.ChunkedNotSupported | BodyNotNeeded)`,
  `send_chunk(data)`, `finish()`. Tracks `_responded: Bool`, `_streaming: Bool`.
  Delegates to `_ConnectionProtocol` behaviors:
  `_handler_respond`, `_handler_start_streaming`, `_handler_send_chunk`,
  `_handler_finish` (`packages/webserver/_connection_protocol.pony:3`).
- `streaming_started.pony` (`packages/webserver/streaming_started.pony:1`):
  primitive returned by `start_streaming()` on success.
- `BodyNotNeeded` (`packages/webserver/body_not_needed.pony:1`): returned by
  `start_streaming()` when already responded or HEAD (framework sends
  headers-only automatically).
- `_Connection` (`packages/webserver/_connection.pony:15`): actor
  `HTTPServerActor & _ConnectionProtocol`. State `_Idle | _HandlerInProgress |
  _Streaming`. `_handler_start_streaming` (`_connection.pony:273`) calls
  `responder.start_chunked_response(...)`, sets `_state = _Streaming`.
  `_handler_send_chunk` (`_connection.pony:316`) calls
  `responder.send_chunk(data)`. `_handler_finish` (`_connection.pony:326`)
  calls `responder.finish_response()` then builds
  `_BufferedResponse._streaming_complete(...)` (`packages/webserver/_buffered_response.pony:76`)
  and runs response interceptors via `_run_after_and_send` (`_connection.pony:391`).
- `_BufferedResponse` (`packages/webserver/_buffered_response.pony:3`): mutable
  response buffer; `_streaming_complete(status, is_head)` constructor sets
  `is_streaming = true`, `body = None`; `_build()` skips Content-Length for
  streaming.
- `ResponseContext` (`packages/webserver/response_context.pony:3`): for response
  interceptors. `is_streaming()` true -> all mutations silently ignored
  (`response_context.pony:47-101`).
- `HandlerReceiver` (`packages/webserver/handler_receiver.pony:1`): lifecycle
  notifications to a handler actor - `dispose()`, `throttled()`,
  `unthrottled()`. Wired by `_Connection.on_throttled()` / `on_unthrottled()`
  (`_connection.pony:114-122`).
- `_FileStreamer` (`packages/webserver/_file_streamer.pony:3`): actor that reads
  a file in 64 KB chunks via self-directed `_read_next()`, sends chunks to a
  `_FileTarget tag`, supports `pause()` / `resume()` driven by
  `throttled()`/`unthrottled()`. Model for actor-driven producers.
- `Timers` is an actor (0.78 drift - `fleet/_shared/rules/0.78-api-drift.md:41`).
- Promise.then -> `next[U]`; `find`/`rfind` raise; Map no `.get`; recover needs
  `end` - see 0.78-api-drift.md.

## 2. Design decision: why not wire-layer extension?

`packages/http/` already provides the complete wire mechanism for chunked
streaming: `start_chunked_response` / `send_chunk` / `finish_response` +
`ChunkSendToken` + `_ResponseQueue` backpressure. The webserver's `RequestHandler`
already wraps these (`request_handler.pony:90-143`) and `_Connection`
already wires them to the responder (`_connection.pony:273-343`).

**Decision: NO change to `packages/http/` is required for chunk 1.** The
framework gap is at the handler-facing level: there is no actor-driven
producer primitive that lets a handler "return a stream of chunks resolved
concurrently by actors" (fleet study CONSOLIDATED.md:156-158) while getting
backpressure, completion, and abort/error handling for free.

If chunk 2 proves a wire-layer extension is unavoidable, it will be justified
here first.

## 3. Handler-facing API (chunk 2 file plan)

The planned public surface lives in `packages/webserver/`:

- `StreamingProducer` - interface (actor contract): a producer of stream
  chunks. `be next_chunk(deliver: StreamingDeliver tag)` asks for one chunk;
   `be complete()`, `be fail(reason: String)` terminal.
- `StreamingDeliver` - tag delivered to the producer: `be chunk(data: ByteSeq)`,
  `be done()`, `be failed(reason: String)`.
- `StreamingProducerAdapter` - actor bridging `StreamingProducer` ->
  `RequestHandler`. Owns backpressure via `ChunkSendToken`/`on_chunk_sent`
  windowing, pauses on `throttled()`, resumes on `unthrottled()`, completes
  via `RequestHandler.finish()`, aborts via `RequestHandler` drop / `dispose()`.
- `StreamingResult` - sum type returned by `start_streaming_producer()`:
  `StreamingStarted | http.ChunkedNotSupported | BodyNotNeeded |
  ConnectionClosed`.
- `RequestHandler.start_streaming_producer(status, headers?,
  producer: StreamingProducer iso)` -> `StreamingResult`.
- `RequestHandler.abort(reason: String)` - abort the active stream.

Wiring additions:
- `_ConnectionProtocol` gains `be _handler_start_producer(token, status,
  headers?, producer)` and `be _handler_abort(token)`.
- `_Connection` implements them, delegating to the new adapter actor.
- `streaming_started.pony` stays as the sync `start_streaming()` success token;
  the producer path uses its own `StreamingResult`.

## 4. Backpressure design

Grounded in existing patterns:

1. **Token-windowed (like `Responder` doc, `responder.pony:48-53`)**:
   adapter sends chunk N, records its `ChunkSendToken`, waits for
   `on_chunk_sent(token)` before sending chunk N+1. Multiple chunks may be in
   flight (window >= 1); a missing callback stalls - documented risk
   (`http_server_lifecycle_event_receiver.pony:117-129`).
2. **TCP-level (`HandlerReceiver`, `handler_receiver.pony:12-21`)**:
   `_Connection.on_throttled()` -> `handler.throttled()`; adapter pauses
   producer via `StreamingDeliver.pause()` equivalent; `on_unthrottled()`
   resumes. Modeled on `_FileStreamer.pause()`/`resume()`
   (`_file_streamer.pony:41-56`).
3. **Queue-level (`_ResponseQueue.throttle()`/`unthrottle()`,
   `_response_queue.pony:172-183`)**: already gates `_flush_data`; adapter
   does not need to reimplement it - it just stops calling `send_chunk()` when
   paused.

## 5. Completion / abort / error paths

- **Completion**: producer calls `StreamingDeliver.done()` -> adapter calls
  `RequestHandler.finish()` (terminal chunk + response interceptors via
  `_BufferedResponse._streaming_complete`, `_connection.pony:326-343`).
- **Abort (client disconnect)**: `_Connection.on_closed()` disposes handler;
  adapter's `dispose()` drops the producer; partial chunks already sent stay
  on the wire (`_file_streamer` note: "client receives whatever was sent").
- **Error mid-stream**: producer calls `StreamingDeliver.failed(reason)` ->
  adapter closes the connection (can't send 504 mid-stream - see
  `_connection.pony:373-387` streaming timeout path which closes instead of
  504).
- **Handler timeout**: `_HandlerTimeoutNotify` (`_connection.pony:345-388`)
  already closes on streaming timeout; adapter relies on it.

## 6. Actor-driven producer model (fleet study CONSOLIDATED.md:158)

"handlers return streams of chunks, resolved concurrently by actors" - the
producer is an actor (e.g., DB query actor, template renderer actor) that
implements `StreamingProducer`. The adapter actor is the single consumer;
each chunk crosses actor boundaries as a `ByteSeq` message. This is the
concurrent-resolution primitive the gap calls for.

## 7. Planned file list (chunk 2)

| File | Kind | Contents |
|------|------|----------|
| `packages/webserver/streaming_producer.pony` | new | `StreamingProducer` interface |
| `packages/webserver/streaming_deliver.pony` | new | `StreamingDeliver` tag |
| `packages/webserver/streaming_result.pony` | new | `StreamingResult` sum type |
| `packages/webserver/streaming_producer_adapter.pony` | new | `StreamingProducerAdapter` actor - producer-to-handler bridge, backpressure, completion, abort |
| `packages/webserver/_streaming_protocol.pony` | new | `_StreamingProtocol` trait - `_handler_start_producer`, `_handler_abort` behaviors added to `_ConnectionProtocol` |
| `packages/webserver/request_handler.pony` | edit | add `start_streaming_producer(...)`, `abort(...)` |
| `packages/webserver/_connection_protocol.pony` | edit | add `_handler_start_producer`, `_handler_abort` |
| `packages/webserver/_connection.pony` | edit | implement new behaviors, delegate to adapter actor |
| `packages/webserver/STREAMING.md` | this doc | design + verification |

## 8. Public type signatures (exact, for chunk 2)

```pony
interface StreamingProducer
  """
  Handler-facing streaming producer contract.
  """
  be next_chunk(deliver: StreamingDeliver tag) =>
    None

  be complete() =>
    None

  be fail(reason: String) =>
    None

interface tag StreamingDeliver
  """
  Deliver one chunk of body data to the response stream.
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

type StreamingResult is
  (
    StreamingStarted
  | http.ChunkedNotSupported
  | BodyNotNeeded
  | http.ConnectionClosed
  )

class ref RequestHandler  # existing - additions below
  fun ref start_streaming_producer(
    status: http.Status,
    headers: (http.Headers val | None) = None,
    producer: StreamingProducer iso)
    : StreamingResult

  fun ref abort(reason: String = "stream aborted") =>
    None

actor StreamingProducerAdapter
  # package-private create; owned by _Connection
```

## 9. Verification

Build command (from package dir, per environment facts):

```
ponyc -Dopenssl_3.0.x --debug -p /home/pony/aslacradio/pony-webframework/packages -o /tmp/opencode/p3c1 packages/webserver
```

Build output (ponyc 0.78.2, exit 0):

```
Building builtin -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/builtin
Building packages/webserver -> /home/pony/aslacradio/pony-webframework/packages/webserver
Building http -> /home/pony/aslacradio/pony-webframework/packages/http
Building net -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/net
Building collections -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections
Building pony_test -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/pony_test
Building random -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/random
Building time -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/time
Building collections/persistent -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections/persistent
Building itertools -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/itertools
Building files -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/files
Building buffered -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/buffered
Building term -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/term
Building promises -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/promises
Building strings -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/strings
Building constrained_types -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/constrained_types
Building signals -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/signals
Building capsicum -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/capsicum
Building format -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/format
Building notifier -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/net/notifier
Building uri -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/uri
Building ./template -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/uri/template
Building crypto -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/crypto
Building encode/base64 -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/encode/base64
Generating
 Reachability
 Selector painting
 Data prototypes
 Data types
 Function prototypes
 Functions
 Descriptors
Verifying webserver
Verifying webserver.builtin
Verifying webserver.http
Verifying webserver.net
Verifying webserver.collections
Verifying webserver.pony_test
Verifying webserver.random
Verifying webserver.time
Verifying webserver.persistent
Verifying webserver.itertools
Verifying webserver.files
Verifying webserver.buffered
Verifying webserver.term
Verifying webserver.promises
Verifying webserver.strings
Verifying webserver.constrained_types
Verifying webserver.signals
Verifying webserver.capsicum
Verifying webserver.format
Verifying webserver.notifier
Verifying webserver.uri
Verifying webserver.template
Verifying webserver.crypto
Verifying webserver.base64
Merging runtime
Emitting 24 per-module LLVM modules
Writing /tmp/opencode/p3c1/webserver.main.bc
Writing /tmp/opencode/p3c1/webserver.builtin.bc
Writing /tmp/opencode/p3c1/webserver.http.bc
Writing /tmp/opencode/p3c1/webserver.net.bc
Writing /tmp/opencode/p3c1/webserver.collections.bc
Writing /tmp/opencode/p3c1/webserver.pony_test.bc
Writing /tmp/opencode/p3c1/webserver.random.bc
Writing /tmp/opencode/p3c1/webserver.time.bc
Writing /tmp/opencode/p3c1/webserver.persistent.bc
Writing /tmp/opencode/p3c1/webserver.itertools.bc
Writing /tmp/opencode/p3c1/webserver.files.bc
Writing /tmp/opencode/p3c1/webserver.buffered.bc
Writing /tmp/opencode/p3c1/webserver.term.bc
Writing /tmp/opencode/p3c1/webserver.promises.bc
Writing /tmp/opencode/p3c1/webserver.strings.bc
Writing /tmp/opencode/p3c1/webserver.constrained_types.bc
Writing /tmp/opencode/p3c1/webserver.signals.bc
Writing /tmp/opencode/p3c1/webserver.capsicum.bc
Writing /tmp/opencode/p3c1/webserver.format.bc
Writing /tmp/opencode/p3c1/webserver.notifier.bc
Writing /tmp/opencode/p3c1/webserver.uri.bc
Writing /tmp/opencode/p3c1/webserver.template.bc
Writing /tmp/opencode/p3c1/webserver.crypto.bc
Writing /tmp/opencode/p3c1/webserver.base64.bc
Linking /tmp/opencode/p3c1/webserver
```

House compiler (`/home/pony/aslacradio/ponyc-main/build/release/ponyc`, exit 0):

```
Building builtin -> /home/pony/aslacradio/ponyc-main/packages/builtin
Building packages/webserver -> /home/pony/aslacradio/pony-webframework/packages/webserver
Building http -> /home/pony/aslacradio/pony-webframework/packages/http
Building net -> /home/pony/aslacradio/ponyc-main/packages/net
Building collections -> /home/pony/aslacradio/ponyc-main/packages/collections
Building pony_test -> /home/pony/aslacradio/ponyc-main/packages/pony_test
Building random -> /home/pony/aslacradio/ponyc-main/packages/pony_test
Building time -> /home/pony/aslacradio/ponyc-main/packages/time
Building collections/persistent -> /home/pony/aslacradio/ponyc-main/packages/collections/persistent
Building itertools -> /home/pony/aslacradio/ponyc-main/packages/itertools
Building files -> /home/pony/aslacradio/ponyc-main/packages/files
Building buffered -> /home/pony/aslacradio/ponyc-main/packages/buffered
Building term -> /home/pony/aslacradio/ponyc-main/packages/term
Building promises -> /home/pony/aslacradio/ponyc-main/packages/promises
Building strings -> /home/pony/aslacradio/ponyc-main/packages/strings
Building constrained_types -> /home/pony/aslacradio/ponyc-main/packages/constrained_types
Building signals -> /home/pony/aslacradio/ponyc-main/packages/signals
Building capsicum -> /home/pony/aslacradio/ponyc-main/packages/capsicum
Building format -> /home/pony/aslacradio/ponyc-main/packages/format
Building notifier -> /home/pony/aslacradio/ponyc-main/packages/net/notifier
Building uri -> /home/pony/aslacradio/ponyc-main/packages/uri
Building ./template -> /home/pony/aslacradio/ponyc-main/packages/uri/template
Building crypto -> /home/pony/aslacradio/ponyc-main/packages/crypto
Building encode/base64 -> /home/pony/aslacradio/ponyc-main/packages/encode/base64
Generating
 Reachability
 Selector painting
 Data prototypes
 Data types
 Function prototypes
 Functions
 Descriptors
Verifying webserver
Verifying webserver.builtin
Verifying webserver.http
Verifying webserver.net
Verifying webserver.collections
Verifying webserver.pony_test
Verifying webserver.random
Verifying webserver.time
Verifying webserver.persistent
Verifying webserver.itertools
Verifying webserver.files
Verifying webserver.buffered
Verifying webserver.term
Verifying webserver.promises
Verifying webserver.strings
Verifying webserver.constrained_types
Verifying webserver.signals
Verifying webserver.capsicum
Verifying webserver.format
Verifying webserver.notifier
Verifying webserver.uri
Verifying webserver.template
Verifying webserver.crypto
Verifying webserver.base64
Merging runtime
Emitting 24 per-module LLVM modules
Writing /tmp/opencode/p3c1-house/webserver.main.bc
Writing /tmp/opencode/p3c1-house/webserver.builtin.bc
Writing /tmp/opencode/p3c1-house/webserver.http.bc
Writing /tmp/opencode/p3c1-house/webserver.net.bc
Writing /tmp/opencode/p3c1-house/webserver.collections.bc
Writing /tmp/opencode/p3c1-house/webserver.pony_test.bc
Writing /tmp/opencode/p3c1-house/webserver.random.bc
Writing /tmp/opencode/p3c1-house/webserver.time.bc
Writing /tmp/opencode/p3c1-house/webserver.persistent.bc
Writing /tmp/opencode/p3c1-house/webserver.itertools.bc
Writing /tmp/opencode/p3c1-house/webserver.files.bc
Writing /tmp/opencode/p3c1-house/webserver.buffered.bc
Writing /tmp/opencode/p3c1-house/webserver.term.bc
Writing /tmp/opencode/p3c1-house/webserver.promises.bc
Writing /tmp/opencode/p3c1-house/webserver.strings.bc
Writing /tmp/opencode/p3c1-house/webserver.constrained_types.bc
Writing /tmp/opencode/p3c1-house/webserver.signals.bc
Writing /tmp/opencode/p3c1-house/webserver.capsicum.bc
Writing /tmp/opencode/p3c1-house/webserver.format.bc
Writing /tmp/opencode/p3c1-house/webserver.notifier.bc
Writing /tmp/opencode/p3c1-house/webserver.uri.bc
Writing /tmp/opencode/p3c1-house/webserver.template.bc
Writing /tmp/opencode/p3c1-house/webserver.crypto.bc
Writing /tmp/opencode/p3c1-house/webserver.base64.bc
Linking /tmp/opencode/p3c1-house/webserver
```

Lint:

```
export PONYPATH=/home/pony/aslacradio/pony-webframework/packages
pony-lint packages/webserver/streaming_producer.pony packages/webserver/streaming_deliver.pony packages/webserver/streaming_result.pony packages/webserver/streaming_producer_adapter.pony packages/webserver/_streaming_protocol.pony
```
(exit 0 - no output, all clean)
