use mare = "mare"
use "net"

actor Listener is TCPListenerActor
  """
  TCP listener that upgrades to WebSocket (via mare) and spawns one `_Connection`
  per accepted socket, handing each the frozen `Routes` and shared `PubSub`.

  Create a `Router`, register path->factory, `build()` to freeze, then start this.
  The `Routes val` and `PubSub tag` are sendable, so they are copied by reference
  into every connection without contention.

  The `out` reference is used only to report a bind failure — a listener that
  can't bind prints a message and stays alive but deaf (pony's TCPListener will
  not retry automatically). Callers should treat that as fatal for their process.
  """
  var _tcp_listener: TCPListener = TCPListener.none()
  let _server_auth: TCPServerAuth
  let _config: mare.WebSocketConfig val
  let _routes: Routes val
  let _pub_sub: PubSub tag
  let _out: OutStream tag

  new create(
    auth: TCPListenAuth,
    host: String,
    port: String,
    routes: Routes val,
    pub_sub: PubSub tag,
    out: OutStream tag)
  =>
    _server_auth = TCPServerAuth(auth)
    _config = mare.WebSocketConfig(host, port)
    _routes = routes
    _pub_sub = pub_sub
    _out = out
    _tcp_listener = TCPListener(auth, host, port, this)

  fun ref _listener(): TCPListener =>
    _tcp_listener

  fun ref _on_accept(fd: U32): _Connection =>
    _Connection(_server_auth, fd, _config, _routes, _pub_sub)

  fun ref _on_listen_failure() =>
    _out.print("Listener: failed to bind to " + _config.host + ":" +
      _config.port)