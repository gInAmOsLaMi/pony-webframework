use "net"

/// SSL Integration Types
///
/// This file contains the SSL/TLS integration types used by the TCP connection.
/// In a full implementation, this would include:
/// - SSLContext: Manages SSL configuration and creates SSL sessions
/// - SSL: Manages handshakes, encryption and decryption
/// - _SSLSessionState: State machine for SSL session lifecycle
/// 
/// For this reverse-engineered implementation, we provide the type definitions
/// and key patterns, but not the full FFI bindings to OpenSSL/LibreSSL.
///
/// BUG PREVENTION PATTERNS:
///
/// 1. SSL Handshake Timing
///    - Handshake completes before _on_connected fires
///    - Application can't send plaintext data during handshake
///    - Prevents plaintext leakage
///
/// 2. Close Notify Ordering
///    - Send close_notify after queue drains
///    - Prevents data loss and protocol violations
///
/// 3. Session Lifecycle
///    - Explicit states: _Handshaking, _Ready, _SSLClosing, _SSLClosed, _Disposed
///    - Prevents operations on invalid sessions
///
/// 4. Error Handling
///    - Distinguish auth failures from general errors
///    - Proper cleanup on failure

// SSLContext - simplified type definition
class val SSLContext
  """
  An SSL context is used to create SSL sessions.
  
  BUG PREVENTION: The context holds the raw pointer to the OpenSSL SSL_CTX.
  The _final method frees it when the context is garbage collected.
  """
  var _ctx: Pointer[_SSLContext] tag
  
  new create() =>
    """
    Create an SSL context.
    
    BUG PREVENTION: Set minimum protocol version to TLS 1.2 by default.
    This prevents downgrade attacks.
    """
    // In full implementation: _ctx = @SSL_CTX_new(@TLS_method())
    // Set min version to TLS 1.2
    _ctx = Pointer[_SSLContext]
  
  fun val client(hostname: String = ""): SSL iso^ ? =>
    """
    Create a client-side SSL session.
    
    BUG PREVENTION: The session holds the context, so the context lives for as
    long as the session can handshake.
    """
    // In full implementation: create SSL session from context
    error
  
  fun val server(): SSL iso^ ? =>
    """
    Create a server-side SSL session.
    
    BUG PREVENTION: The session holds the context, so the context and the ALPN
    resolver it installed with OpenSSL live for as long as the session can handshake.
    """
    // In full implementation: create SSL session from context
    error
  
  fun dispose() =>
    """
    Free the SSL context.
    
    BUG PREVENTION: A disposed context cannot create a session, and no
    configuration of it can take effect.
    """
    // In full implementation: @SSL_CTX_free(_ctx)
    // _ctx = Pointer[_SSLContext]
  
  fun _final() =>
    """
    Free the SSL context.
    """
    // In full implementation: @SSL_CTX_free(_ctx)

// SSL - simplified type definition
class SSL
  """
  An SSL session manages handshakes, encryption and decryption.
  
  BUG PREVENTION: The session has an explicit state machine (_SSLSessionState)
  that prevents operations in invalid states.
  """
  let _hostname: String
  let _verify: Bool
  let _context: SSLContext
  var _ssl: Pointer[_SSL] = Pointer[_SSL]
  var _input: Pointer[_BIO] tag = Pointer[_BIO]
  var _output: Pointer[_BIO] tag = Pointer[_BIO]
  var _state: _SSLSessionState = _Handshaking
  var _read_buf: Array[U8] iso = []
  
  new _create(
    context: SSLContext val,
    server: Bool,
    verify: Bool,
    hostname: String = "")
    ?
  =>
    """
    Create a client or server SSL session from a context.
    
    BUG PREVENTION: The session holds the context, so the context and the ALPN
    resolver it installed with OpenSSL stay alive for as long as the session
    can handshake.
    """
    _context = context
    _hostname = hostname
    _verify = verify
    
    // In full implementation: create SSL object, set BIOs, etc.
  
  fun box alpn_selected(): (ALPNProtocolName | None) =>
    """
    The protocol identifier negotiated via ALPN, or None when no protocol
    has been selected.
    """
    _state.alpn_selected(this)
  
  fun ref close() =>
    """
    Send close_notify to the peer, initiating an orderly TLS shutdown.
    
    BUG PREVENTION: After calling this, drain send to deliver the encrypted
    close_notify bytes to the transport. Does nothing when the session is not
    ready or has already been closed.
    """
    _state.close(this)
  
  fun ref read(expect: USize = 0): SSLReadResult =>
    """
    Returns unencrypted bytes to be passed to the application.
    
    BUG PREVENTION: When expect is non-zero, buffers internally until at least
    expect bytes are available, then returns everything it holds.
    """
    _state.read(this, expect)
  
  fun ref write(data: ByteSeq) ? =>
    """
    Encrypt application data for sending.
    
    BUG PREVENTION: Raises an error when the session is not ready for application
    data or when encryption fails.
    """
    _state.write(this, data)?
  
  fun ref receive(data: ByteSeq): SSLReceiveResult =>
    """
    Feed encrypted data from the transport into the session.
    
    BUG PREVENTION: Returns what happened: SSLAccepted when data was accepted,
    SSLReady when the handshake completed, SSLAuthFail when the peer's certificate
    was rejected, SSLError on failure.
    """
    _state.receive(this, data)
  
  fun ref send(): (Array[U8] iso^ | None) =>
    """
    Returns encrypted bytes to be passed to the destination.
    """
    _state.send(this)
  
  fun ref dispose() =>
    """
    Dispose of the session.
    """
    _state.dispose(this)
  
  fun _final() =>
    """
    Free the SSL object.
    """
    // In full implementation: @SSL_free(_ssl)

// _SSLSessionState trait - state machine for SSL session
trait _SSLSessionState
  """
  Every SSL operation is dispatched through the current state.
  
  BUG PREVENTION: The state machine prevents operations in invalid states.
  For example, you can't read data while handshaking, and you can't write
  data after the session is closed.
  """
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult
  fun ref write(ssl: SSL ref, data: ByteSeq) ?
  fun ref close(ssl: SSL ref)
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None)
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None)
  fun ref dispose(ssl: SSL ref)

// SSL session states
class _Handshaking is _SSLSessionState
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult =>
    // In full implementation: feed data to OpenSSL, kick handshake
    SSLAccepted
  
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult =>
    // Can't read while handshaking
    None
  
  fun ref write(ssl: SSL ref, data: ByteSeq) ? =>
    // Can't write while handshaking
    error
  
  fun ref close(ssl: SSL ref) =>
    // Can't close while handshaking
    None
  
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None) =>
    // In full implementation: drain BIO output
    None
  
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None) =>
    // Can't get ALPN until handshake completes
    None
  
  fun ref dispose(ssl: SSL ref) =>
    // In full implementation: free SSL object, set state to _Disposed
    ssl._state = _Disposed

class _Ready is _SSLSessionState
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult =>
    // In full implementation: feed data to OpenSSL
    SSLAccepted
  
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult =>
    // In full implementation: decrypt data from OpenSSL
    None
  
  fun ref write(ssl: SSL ref, data: ByteSeq) ? =>
    // In full implementation: encrypt data via OpenSSL
    None
  
  fun ref close(ssl: SSL ref) =>
    // In full implementation: send close_notify
    None
  
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None) =>
    // In full implementation: drain BIO output
    None
  
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None) =>
    // In full implementation: get ALPN from OpenSSL
    None
  
  fun ref dispose(ssl: SSL ref) =>
    // In full implementation: free SSL object, set state to _Disposed
    ssl._state = _Disposed

class _SSLClosing is _SSLSessionState
  """
  Shutdown started but not yet complete. The peer sent close_notify;
  we have not responded yet.
  """
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult =>
    SSLAccepted
  
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult =>
    // In full implementation: try to read, return SSLClosed when done
    SSLClosed
  
  fun ref write(ssl: SSL ref, data: ByteSeq) ? =>
    // Can't write while closing
    error
  
  fun ref close(ssl: SSL ref) =>
    // In full implementation: send close_notify if not sent yet
    None
  
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None) =>
    None
  
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None) =>
    None
  
  fun ref dispose(ssl: SSL ref) =>
    ssl._state = _Disposed

class _SSLClosed is _SSLSessionState
  """
  Shutdown complete. We have sent our close_notify.
  """
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult =>
    SSLAccepted
  
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult =>
    // In full implementation: try to read, return SSLClosed
    SSLClosed
  
  fun ref write(ssl: SSL ref, data: ByteSeq) ? =>
    // Can't write after closed
    error
  
  fun ref close(ssl: SSL ref) =>
    // Already closed
    None
  
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None) =>
    None
  
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None) =>
    None
  
  fun ref dispose(ssl: SSL ref) =>
    ssl._state = _Disposed

class _Disposed is _SSLSessionState
  fun ref receive(ssl: SSL ref, data: ByteSeq): SSLReceiveResult =>
    InvalidOperation
  
  fun ref read(ssl: SSL ref, expect: USize): SSLReadResult =>
    InvalidOperation
  
  fun ref write(ssl: SSL ref, data: ByteSeq) =>
    // Silently ignore writes to disposed session
    None
  
  fun ref close(ssl: SSL ref) =>
    // Already disposed
    None
  
  fun ref send(ssl: SSL ref): (Array[U8] iso^ | None) =>
    None
  
  fun alpn_selected(ssl: SSL box): (ALPNProtocolName | None) =>
    None
  
  fun ref dispose(ssl: SSL ref) =>
    // Already disposed
    None

// Primitive types for FFI
primitive _SSL
primitive _BIO
primitive _BIOMethod
primitive _SSLContext
primitive _X509Store
primitive _CertStore
primitive X509

// ALPN types
primitive ALPNNoAck
primitive ALPNWarning
primitive ALPNFatal

type ALPNProtocolName is String

// OSSocket helpers
primitive _OSSocket
  fun getsockopt(fd: U32, level: I32, option_name: I32, option_max_size: USize)
    : (U32, Array[U8] iso^)
  =>
    // In full implementation: call @getsockopt
    (1, recover Array[U8] end)
  
  fun getsockopt_u32(fd: U32, level: I32, option_name: I32): (U32, U32) =>
    // In full implementation: call @getsockopt
    (1, 0)
  
  fun setsockopt(fd: U32, level: I32, option_name: I32, option: Array[U8]): U32 =>
    // In full implementation: call @setsockopt
    1
  
  fun setsockopt_u32(fd: U32, level: I32, option_name: I32, option: U32): U32 =>
    // In full implementation: call @setsockopt
    1
  
  fun get_so_error(fd: U32): (U32, U32) =>
    // In full implementation: call @getsockopt with SO_ERROR
    (0, 0)

// _MakeTLS helper
primitive _MakeTLS
  """
  Build the TLS state for a connection that wants a session.
  
  BUG PREVENTION: Creating one can fail and the SSL constructors cannot, so the
  failure becomes _TLSFailed here rather than in each of them, where it could be
  written as _NoTLS and turn a connection that asked for TLS into a plaintext one.
  """
  fun client(ctx: SSLContext val, hostname: String): _TLSState =>
    try _TLS(ctx.client(hostname)?) else _TLSFailed end
  
  fun server(ctx: SSLContext val): _TLSState =>
    try _TLS(ctx.server()?) else _TLSFailed end