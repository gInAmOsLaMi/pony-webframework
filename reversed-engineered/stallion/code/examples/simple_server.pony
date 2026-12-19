use "../stallion"
use "net"

actor Main
  new create(env: Env) =>
    let auth = TCPListenAuth(env.root)
    MyListener(auth, "localhost", "8080")

actor MyListener is TCPListenerActor
  var _tcp_listener: TCPListener = TCPListener.none()
  let _server_auth: TCPServerAuth
  let _config: ServerConfig

  new create(auth: TCPListenAuth, host: String, port: String) =>
    _server_auth = TCPServerAuth(auth)
    _config = ServerConfig(host, port)
    _tcp_listener = TCPListener(auth, host, port, this)

  fun ref _listener(): TCPListener => _tcp_listener

  fun ref _on_accept(fd: U32): TCPConnectionActor =>
    MyServer(_server_auth, fd, _config)

actor MyServer is HTTPServerActor
  var _http: HTTPServer = HTTPServer.none()

  new create(auth: TCPServerAuth, fd: U32, config: ServerConfig) =>
    _http = HTTPServer(auth, fd, this, config)

  fun ref _http_connection(): HTTPServer => _http

  fun ref on_request_complete(request': Request val, responder: Responder) =>
    let body: String val = "Hello, World!"
    let response = ResponseBuilder(StatusOK)
      .add_header("Content-Type", "text/plain")
      .add_header("Content-Length", body.size().string())
      .finish_headers()
      .add_chunk(body)
      .build()
    responder.respond(response)
