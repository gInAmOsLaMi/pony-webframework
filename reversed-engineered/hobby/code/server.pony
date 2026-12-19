use "time"
use "net"
use stallion = "stallion"

actor Server is TCPListenerActor
  """
  HTTP/HTTPS server that accepts connections and dispatches requests
  through a compiled routing tree.

  Created with a `BuiltApplication` (from `Application.build()`) and a
  `ServerNotify` for lifecycle events. Two constructors prevent
  accidentally serving HTTP when HTTPS is intended.

  Call `dispose()` to shut down. In-flight connections drain naturally.
  """
  var _tcp_listener: TCPListener = TCPListener.none()
  let _server_auth: TCPServerAuth
  let _config: stallion.ServerConfig
  let _router: _Router val
  let _notify: ServerNotify
  let _timers: Timers tag
  let _timeout_ns: U64
  let _ssl_ctx: (SSLContext val | None)
  var _state: _ServerState = _ServerStarting

  new create(
    auth: TCPListenAuth,
    app: BuiltApplication,
    notify: ServerNotify,
    host: String = "localhost",
    port: String = "0",
    handler_timeout: (U64 | None) = 30_000,
    config: stallion.ServerConfig =
      stallion.ServerConfig("localhost", "0"))
  =>
    _server_auth = TCPServerAuth(auth)
    _config = config
    _router = app._get_router()
    _notify = notify
    _timers = Timers
    _timeout_ns = _HandlerTimeoutToNs(handler_timeout)
    _ssl_ctx = None
    _tcp_listener = TCPListener(auth, host, port, this)

  new ssl(
    auth: TCPListenAuth,
    app: BuiltApplication,
    notify: ServerNotify,
    ssl_ctx: SSLContext val,
    host: String = "localhost",
    port: String = "0",
    handler_timeout: (U64 | None) = 30_000,
    config: stallion.ServerConfig =
      stallion.ServerConfig("localhost", "0"))
  =>
    _server_auth = TCPServerAuth(auth)
    _config = config
    _router = app._get_router()
    _notify = notify
    _timers = Timers
    _timeout_ns = _HandlerTimeoutToNs(handler_timeout)
    _ssl_ctx = ssl_ctx
    _tcp_listener = TCPListener(auth, host, port, this)

  be dispose() =>
    """
    Shut down the server. Closes the listener and disposes the shared
    timer actor. In-flight connections drain naturally. Idempotent.
    """
    _state = _state.dispose(this)

  be _connection_failed(reason: String) =>
    _state.connection_failed(this, reason)

  fun ref _listener(): TCPListener =>
    _tcp_listener

  fun ref _on_accept(fd: U32): TCPConnectionActor =>
    _state.on_accept(this, fd)

  fun ref _on_listening() =>
    _state = _state.on_listening(this)

  fun ref _on_listen_failure() =>
    _state = _state.on_listen_failure(this)

  fun ref _on_closed() =>
    _state = _state.on_closed(this)

  fun ref _do_dispose() =>
    _tcp_listener.close()
    _timers.dispose()

  fun ref _do_accept(fd: U32): TCPConnectionActor =>
    _Connection(
      _server_auth, fd, _config, _router,
      _timers, _timeout_ns, this, _ssl_ctx)

  fun ref _do_listening() =>
    try
      (let host, let port) = _tcp_listener.local_address().name()?
      _notify.listening(this, host, port)
    else
      _notify.listening(this, "", "")
    end

  fun ref _do_listen_failed() =>
    _timers.dispose()
    _notify.listen_failed(this, "failed to start listener")

  fun ref _do_closed() =>
    _timers.dispose()
    _notify.closed(this)

  fun ref _do_connection_failed(reason: String) =>
    _notify.connection_failed(this, reason)

primitive _HandlerTimeoutToNs
  fun apply(handler_timeout: (U64 | None)): U64 =>
    match handler_timeout
    | let t: U64 => t * 1_000_000
    else
      0
    end