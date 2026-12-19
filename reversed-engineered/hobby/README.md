# Hobby — Reverse-Engineered Implementation

## Overview

Hobby is an HTTP web framework for Pony, built on top of Stallion (an HTTP/1.1 server library). It provides route registration with a segment trie router, request/response interceptors, route groups, static file serving, signed cookies, and handler timeouts.

The framework follows a **build-then-freeze** pattern: you build routes in a mutable `Application`, call `build()` to validate and compile them into an immutable `BuiltApplication`, then pass that to `Server` to start listening. This split is the primary bug-prevention mechanism — it makes it impossible to serve with an unvalidated route tree.

## What I Studied

I studied the upstream hobby source at `/home/pony/aslacradio/ponylang/hobby/` (v0.20.0), focusing on:

### Architecture

The upstream has these key components:

- **`Application`** (`application.pony`) — mutable route builder. Registers routes via `.>` chaining (`get`, `post`, etc.), accepts app-level interceptors, and accepts `RouteGroup` objects. `build()` validates and freezes into `BuiltApplication`.

- **`BuiltApplication`** (`built_application.pony`) — opaque proof token. No public methods. Contains the frozen `_Router val`. Exists solely to prove configuration was valid.

- **`Server`** (`server.pony`) — actor that accepts TCP connections and dispatches through the routing tree. Uses a state machine (`_ServerStarting`, `_ServerListening`, `_ServerDisposed`) for lifecycle management.

- **`_Connection`** (`_connection.pony`) — actor handling a single HTTP connection. Implements Stallion's `HTTPServerActor` and the package-private `_ConnectionProtocol`. Uses a monotonic token for async correlation.

- **`_Router`** / **`_RouterBuilder`** / **`_TreeNode`** / **`_BuildNode`** (`_router.pony`) — segment trie router. Mutable builder nodes are frozen into immutable lookup nodes. Interceptors are pre-computed at freeze time.

- **`RequestHandler`** (`request_handler.pony`) — handler's interface to the connection. Tracks response state to prevent double-response.

- **`RouteGroup`** (`route_group.pony`) — groups routes under a shared prefix and interceptors. Groups can be nested.

- **`ServeFiles`** (`serve_files.pony`) — static file serving with ETag, Last-Modified, conditional requests, and chunked streaming for large files.

### Key Bug-Prevention Design Decisions

1. **Build-then-freeze split**: `Application.build()` returns `(BuiltApplication | ConfigError)`. The `BuiltApplication` is an opaque proof token with no public methods. You cannot construct one without going through validation. This prevents serving with an unvalidated route tree.

2. **Token + state machine for async correlation**: `_Connection` uses a monotonic `_current_token` counter. Each handler gets a unique token. When the handler responds, the connection checks `(state is _HandlerInProgress) and (token == _current_token)` before processing. Stale tokens from disposed or timed-out handlers are silently dropped, preventing cross-request contamination.

3. **Pre-computed interceptor accumulation**: At freeze time (`_BuildNode.freeze()`), accumulated interceptors from root to each node are concatenated with per-route interceptors. The resulting `_MethodEntry` carries the final interceptor array. Lookup is zero-allocation — no concatenation at request time.

4. **Typed-decision middleware**: `RequestInterceptor.apply()` returns `InterceptResult` (a union of `InterceptPass | InterceptRespond`). The compiler forces an explicit decision — an interceptor that forgets to choose won't compile.

5. **Response idempotency**: `RequestHandler.respond()` checks `_responded` before sending. The first call sends; subsequent calls are silently ignored. This prevents double-response bugs.

6. **Group validation before tree insertion**: `_ValidateGroups` checks for empty prefixes, special characters (`:` or `*`), and overlapping prefixes before any tree building happens. This catches configuration errors early with clear messages.

7. **Path traversal prevention**: `ServeFiles` uses Pony's `FilePath.from()`, which rejects any resolved path that is not a child of the base directory. The capability system prevents path traversal attacks.

8. **Server state machine**: `_ServerState` trait with `_ServerStarting`, `_ServerListening`, `_ServerDisposed` classes. Each state handles all events. The state machine is the single place to understand what happens in each state.

## My Reverse-Engineered Implementation

### Structure

```
code/
  hobby.pony              — package documentation
  application.pony         — mutable route builder
  built_application.pony   — opaque proof token
  server.pony              — HTTP/HTTPS server actor
  server_notify.pony       — lifecycle event interface
  request_handler.pony     — handler's interface to connection
  handler_context.pony     — request context passed to factories
  handler_factory.pony     — type alias for handler factories
  handler_receiver.pony    — lifecycle notification interface
  request_interceptor.pony — synchronous request interceptor interface
  response_interceptor.pony — synchronous response interceptor interface
  response_context.pony    — context for response interceptors
  intercept_result.pony    — InterceptPass, InterceptRespond, InterceptResult
  route_group.pony         — route grouping with shared prefix/interceptors
  serve_files.pony         — static file serving
  content_types.pony       — MIME type mapping
  cookie_signing_key.pony  — HMAC-SHA256 signing key
  signed_cookie.pony       — cookie signing/verification
  signed_cookie_error.pony — cookie error types
  streaming_started.pony   — streaming result type
  body_not_needed.pony     — streaming result type
  config_error.pony        — configuration error type
  _router.pony             — segment trie router (builder + immutable)
  _connection.pony         — per-connection actor
  _connection_protocol.pony — handler→connection protocol
  _server_state.pony       — server lifecycle state machine
  _buffered_response.pony  — mutable response buffer
  _route_match.pony        — route lookup result types
  _method_entry.pony       — method-keyed handler entry
  _route_definition.pony   — route registration record
  _group_info.pony         — group metadata for tree building
  _validate_groups.pony    — group configuration validation
  _run_interceptors.pony   — interceptor execution primitives
  _file_streamer.pony      — chunked file reader
  _file_target.pony        — file streamer target interface
  _serve_files_handler.pony — large file streaming handler
  _e_tag.pony              — ETag computation and matching
  _http_date.pony          — RFC 7231 HTTP-date formatting
  _handler_timeout_notify.pony — timer notify for handler timeouts
  _unreachable.pony        — panic primitive
```

### Composition with Stallion

The package composes with the reverse-engineered stallion at `/home/pony/aslacradio/pony-webframework/reversed-engineered/stallion/code/`. It uses stallion's:
- `HTTPServer` / `HTTPServerActor` for HTTP parsing and connection management
- `Responder` for sending responses (complete and chunked)
- `ResponseBuilder` for constructing well-formed HTTP responses
- `Status`, `Method`, `Headers`, `Version` for HTTP vocabulary
- `ServerConfig` for parser configuration

### Compilation

The package compiles successfully with:
```
ponyc --debug --thin-lto -Dopenssl_3.0.x --path=.../stallion/code .
```

A test main (`test_main.pony`) verifies that the basic API works: building an application with routes, compiling it, and running it.

## Why I Wrote It This Way

### 1. Build-then-freeze split

**Why**: Prevents serving with an unvalidated route tree. The `BuiltApplication` is an opaque proof token — you can't construct one without going through `Application.build()`, which validates all configuration.

**Bug prevented**: Serving with overlapping routes, conflicting param names, or invalid group prefixes. These would cause runtime errors or undefined behavior if caught after the server starts.

### 2. Token + state machine for async correlation

**Why**: Handlers are async actors. When a handler responds, the connection needs to know which request it's responding to. The monotonic token ensures that stale responses (from disposed or timed-out handlers) are silently dropped.

**Bug prevented**: Cross-request contamination. Without tokens, a handler that responds after a timeout could corrupt the state of the next request on the same connection.

### 3. Pre-computed interceptor accumulation

**Why**: Interceptors are accumulated at build time (root → node → method entry), not at request time. The `_MethodEntry` carries the final interceptor array. Lookup is zero-allocation.

**Bug prevented**: Interceptor ordering bugs. If interceptors were concatenated at request time, the order could depend on traversal path, leading to inconsistent behavior.

### 4. Typed-decision middleware

**Why**: `RequestInterceptor.apply()` returns `InterceptResult` (a union). The compiler forces an explicit decision — an interceptor that forgets to choose won't compile.

**Bug prevented**: Interceptors that accidentally pass requests through without making a decision. This would silently skip authentication or other checks.

### 5. Response idempotency

**Why**: `RequestHandler.respond()` checks `_responded` before sending. The first call sends; subsequent calls are silently ignored.

**Bug prevented**: Double-response bugs. If a handler accidentally calls `respond()` twice (e.g., in an error path), the second call is ignored rather than corrupting the connection state.

### 6. Group validation before tree insertion

**Why**: `_ValidateGroups` checks for empty prefixes, special characters, and overlapping prefixes before any tree building happens.

**Bug prevented**: Configuration errors that would cause confusing runtime behavior. Catching these early with clear messages is better than debugging a route that doesn't match.

### 7. Path traversal prevention

**Why**: `ServeFiles` uses Pony's `FilePath.from()`, which rejects any resolved path that is not a child of the base directory.

**Bug prevented**: Path traversal attacks (e.g., `../../etc/passwd`). The capability system makes this impossible to bypass.

### 8. Server state machine

**Why**: `_ServerState` trait with three states. Each state handles all events. The state machine is the single place to understand what happens in each state.

**Bug prevented**: Events arriving in the wrong state. For example, `dispose()` called while listening should close the listener and transition to disposed, not try to accept new connections.

## Bug-Prevention Insights

### Where bugs could sneak in

1. **Route conflicts**: Two routes with the same method and path, or conflicting param names at the same position. The build-time validation catches these.

2. **Stale handler responses**: A handler that responds after a timeout could corrupt the next request. The token mechanism prevents this.

3. **Interceptor ordering**: Interceptors must run in a predictable order (app → group → route). The pre-computed accumulation ensures this.

4. **Double-response**: A handler calling `respond()` twice. The `_responded` flag prevents this.

5. **Path traversal**: A malicious request trying to escape the served directory. `FilePath.from()` prevents this.

6. **Group prefix conflicts**: Two groups with the same prefix, or a group with an empty prefix. `_ValidateGroups` catches these.

7. **Wildcard after segments**: A route like `/files/*path/extra` where the wildcard is not the last segment. The build-time validation catches this.

8. **HTTP/1.0 chunked encoding**: HTTP/1.0 doesn't support chunked transfer encoding. `RequestHandler.start_streaming()` checks the version and returns `ChunkedNotSupported`.

### How the design prevents them

- **Type system**: `BuiltApplication` is an opaque proof token. `InterceptResult` forces explicit decisions. `FilePath` capability prevents path traversal.
- **State machines**: Server lifecycle, connection states, and response states are all explicit state machines.
- **Tokens**: Monotonic tokens prevent cross-request contamination.
- **Pre-computation**: Interceptor accumulation at build time prevents ordering bugs.
- **Validation**: Build-time validation catches configuration errors early.

## Potential Upstream Bugs

1. **`_RouteMiss._interceptor_count()` comparison**: When multiple branches return `_RouteMiss`, the code compares interceptor counts to pick the "deepest" miss. This is a heuristic — a miss with more interceptors isn't necessarily deeper. Two branches at the same depth but different interceptor counts could pick the wrong one.

2. **`_MethodNotAllowed` method merging**: When multiple branches return 405, the code merges their allowed methods. The first 405's interceptors are kept, but the merged methods list might not be a superset of all possible methods. This could lead to an incomplete `Allow` header.

3. **Streaming timeout cleanup**: When a timeout fires during streaming, the connection is closed and state is reset. But the handler actor might still be running and could try to send more chunks. The token check should prevent this, but it's a subtle interaction.

4. **`ServeFiles` wildcard name assumption**: `ServeFiles` assumes the wildcard parameter is named `filepath`. If a route uses a different wildcard name (e.g., `*path`), the handler will return 500. This is documented but could be a source of confusion.

5. **`_BufferedResponse._build()` body size calculation**: The match on `body` uses `String val` and `Array[U8] val` patterns. If the body is a different capability (e.g., `String ref`), the match would fall through to the `else` branch and report size 0. This is unlikely in practice but could happen if the type system is bypassed.

## Open Questions

1. **Why does `_RouteMiss` carry interceptors?** The comment says it's for running interceptors on 404 responses. But why would you want to run interceptors on a 404? The answer is: an auth interceptor on `/api` should reject unauthenticated requests to `/api/nonexistent`, not reveal that the path doesn't exist.

2. **Why is `_MethodNotAllowed` separate from `_RouteMiss`?** The distinction matters for the `Allow` header. A 405 response includes the list of allowed methods; a 404 doesn't. The type system enforces this distinction.

3. **Why does `RouteGroup` use `iso` instead of `ref`?** The group is consumed when passed to `Application.group()` or another `RouteGroup.group()`. Using `iso` prevents accidental use after consumption.

4. **Why does `_Connection` use a state machine instead of just a flag?** The states are `_Idle`, `_HandlerInProgress`, and `_Streaming`. Each state has different valid transitions. A state machine makes these transitions explicit and prevents invalid transitions.

5. **Why does `ServeFiles` have a chunk threshold?** Small files are served as a single response with `Content-Length`. Large files use chunked streaming. The threshold (default 1 MB) balances memory usage against response latency. Below the threshold, the file is read into memory and sent at once. Above it, the file is streamed in 64 KB chunks.