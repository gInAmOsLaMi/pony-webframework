use "net"

/// Connection State Machine
/// 
/// BUG PREVENTION DESIGN:
/// 
/// The state machine pattern prevents operations in invalid states. Each state
/// explicitly handles its responsibilities, making it impossible to accidentally:
/// - Send plaintext data before SSL handshake completes
/// - Send data on a closed connection
/// - Accept data on a connection that's still connecting
/// - Leak file descriptors from failed connection attempts
/// 
/// Without the state machine, you'd need:
///   if _state == OPEN and _connected and not _closing and not _closed and ... then
///     // send data
///   else
///     // return error
///   end
/// 
/// This is error-prone. You might forget to check _ssl_handshaking and send
/// plaintext data before the handshake completes.
/// 
/// With the state machine:
///   _state.send(data)  // Each state knows what's valid
/// 
/// States:
/// - _ConnectionNone: Placeholder before real initialization
/// - _ClientConnecting: Waiting for connection to establish
/// - _SSLHandshaking: TCP connected, SSL handshake in progress
/// - _TLSUpgrading: STARTTLS upgrade in progress
/// - _Open: Ready for application data
/// - _Closing: Graceful shutdown in progress
/// - _UnconnectedClosing: Draining inflight connections after close during connecting
/// - _Closed: Terminal state

trait ref _ConnectionState
  """
  One state in the connection lifecycle. TCPConnection._state holds the current
  one, and lifecycle-gated operations dispatch through it.
  """
  
  fun ref own_event(conn: _TCPConnection ref, flags: U32)
    """
    Handle an ASIO event for this connection's own socket event.
    """

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
    """
    Handle an ASIO event that is not this connection's socket event (a Happy
    Eyeballs straggler).
    """

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
    """
    Send data, or return why it can't be sent in this state.
    """

  fun ref close(conn: _TCPConnection ref)
    """
    Graceful close from this state.
    """

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause)
    """
    Non-graceful close from this state, routing cause to a failure callback.
    """

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
    """
    Upgrade to TLS, or return why it can't happen in this state.
    """

  fun ref drained(conn: _TCPConnection ref)
    """
    The pending write queue is empty. A state that defers work until then
    does it here, and re-checks anything it depends on.
    """

  fun ref read_again(conn: _TCPConnection ref)
    """
    Resume reading after a yield, if this state still reads.
    """

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
    """
    The SSL session reached SSLReady. Only the handshake states act.
    """

  fun is_closed(): Bool
    """
    The connection is closed or closing.
    """

  fun sends_allowed(): Bool
    """
    Sends are accepted in this state.
    """

// Placeholder state before real initialization
class _ConnectionNone is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    _Unreachable()

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    _Unreachable()

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    _Unreachable()
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    _Unreachable()

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    // _finish_initialization is a self→self message queued during the
    // constructor. dispose() comes from an external actor. Different senders
    // have no ordering guarantee, so dispose() can arrive first. Transition
    // to _Closed so _finish_initialization sees it and skips ASIO event creation.
    conn._set_state(_Closed)
    conn._close_raw_fd()
    conn._dispose_tls()

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    _Unreachable()
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) =>
    _Unreachable()

  fun ref read_again(conn: _TCPConnection ref) =>
    _Unreachable()

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    _Unreachable()

  fun is_closed(): Bool => false
  fun sends_allowed(): Bool => false

// Client connecting state - waiting for connection to establish
class _ClientConnecting is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    _Unreachable()

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    // Check errored before the writeable/readable guard. An errored event
    // must NOT flow into _is_socket_connected — the FD might appear
    // "connected" via getsockopt(SO_ERROR) even though its ASIO subscription
    // is broken.
    if AsioEvent.errored(flags) then
      let fd = PonyAsio.event_fd(event)
      conn._decrement_inflight()
      conn._connecting_event_failed(event, fd)
      return
    end

    if not (AsioEvent.writeable(flags) or AsioEvent.readable(flags)) then
      return
    end

    let fd = PonyAsio.event_fd(event)
    conn._decrement_inflight()

    if conn._is_socket_connected(fd) then
      conn._establish_connection(event, fd)
    else
      conn._connecting_event_failed(event, fd)
    end

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    // Can't send while connecting
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    // Close during connecting = transition to draining state
    conn._set_state(_UnconnectedClosing)

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_connecting(cause)

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) =>
    _Unreachable()

  fun ref read_again(conn: _TCPConnection ref) =>
    None

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    _Unreachable()

  fun is_closed(): Bool => false
  fun sends_allowed(): Bool => false

// SSL handshaking state - TCP connected, SSL handshake in progress
class _SSLHandshaking is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    conn._dispatch_io_event(flags)

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    // Happy Eyeballs straggler — clean up
    conn._decrement_inflight()
    conn._straggler_cleanup(event)

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    // Can't send app data during handshake
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    // Can't drain gracefully during handshake — nothing to FIN
    conn.hard_close()

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_ssl_handshaking(cause)

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) => None

  fun ref read_again(conn: _TCPConnection ref) =>
    conn._do_read_again()

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    // Handshake complete - transition to open state
    conn._set_state(_Open)
    conn._cancel_connect_timer()
    conn._arm_idle_timer()
    
    match \exhaustive\ s
    | let c: ClientLifecycleEventReceiver ref => c._on_connected()
    | let srv: ServerLifecycleEventReceiver ref => srv._on_started()
    end

  fun is_closed(): Bool => false
  fun sends_allowed(): Bool => false

// TLS upgrading state - STARTTLS upgrade in progress
class _TLSUpgrading is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    conn._dispatch_io_event(flags)

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    // Happy Eyeballs straggler — clean up
    conn._decrement_inflight()
    conn._straggler_cleanup(event)

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    // Can't send during TLS upgrade
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    // Can't send FIN during TLS handshake
    conn.hard_close()

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_tls_upgrading(cause)

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSAlreadyTLS

  fun ref drained(conn: _TCPConnection ref) => None

  fun ref read_again(conn: _TCPConnection ref) =>
    conn._do_read_again()

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    // Upgrade complete - back to open state, now encrypted
    conn._set_state(_Open)
    s._on_tls_ready()

  fun is_closed(): Bool => false
  fun sends_allowed(): Bool => false

// Open state - ready for application data
class _Open is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    conn._dispatch_io_event(flags)

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    // Happy Eyeballs straggler — clean up
    conn._decrement_inflight()
    conn._straggler_cleanup(event)

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    conn._do_send(data)

  fun ref close(conn: _TCPConnection ref) =>
    // Graceful close: transition to closing, drain writes, then send FIN
    conn._set_state(_Closing)
    conn._cancel_idle_timer()
    conn._mark_close_notify_pending()
    conn._initiate_shutdown()

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_connected()

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    conn._do_start_tls(ssl_ctx, host)

  fun ref drained(conn: _TCPConnection ref) => None

  fun ref read_again(conn: _TCPConnection ref) =>
    conn._do_read_again()

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    // Already open: the handshake completed on the way in
    None

  fun is_closed(): Bool => false
  fun sends_allowed(): Bool => true

// Closing state - graceful shutdown in progress
class _Closing is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    // No trailing _initiate_shutdown(): the FIN waits on the write queue
    // emptying, and drained is where that becomes true.
    conn._dispatch_io_event(flags)

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    // Happy Eyeballs straggler — clean up
    conn._decrement_inflight()
    conn._straggler_cleanup(event)

    // Inflight drained — try to advance the shutdown sequence
    conn._initiate_shutdown()

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    // Can't send new data while closing
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    // Already closing, no-op
    None

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_connected()

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) =>
    // Queue empty - now safe to send FIN
    conn._close_notify_then_shutdown()

  fun ref read_again(conn: _TCPConnection ref) =>
    conn._do_read_again()

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    // Already open: the handshake completed on the way in
    None

  fun is_closed(): Bool => true
  fun sends_allowed(): Bool => false

// Unconnected closing state - draining inflight connections after close during connecting
class _UnconnectedClosing is _ConnectionState
  """
  Draining inflight Happy Eyeballs connections after close() during the
  connecting phase. The failure callback is deferred until all inflight
  connections drain. hard_close() can interrupt this drain.
  """
  
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    _Unreachable()

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    let remaining = conn._decrement_inflight()
    conn._straggler_cleanup(event)

    if remaining == 0 then
        conn._hard_close_connecting(_UnspecifiedCause)
    end

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    None

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    conn._hard_close_connecting(cause)

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) =>
    _Unreachable()

  fun ref read_again(conn: _TCPConnection ref) =>
    None

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    _Unreachable()

  fun is_closed(): Bool => true
  fun sends_allowed(): Bool => false

// Closed state - terminal state
class _Closed is _ConnectionState
  fun ref own_event(conn: _TCPConnection ref, flags: U32) =>
    None

  fun ref foreign_event(conn: _TCPConnection ref,
    event: AsioEventID,
    flags: U32)
  =>
    if not (AsioEvent.errored(flags) or AsioEvent.writeable(flags) or
      AsioEvent.readable(flags))
    then
      return
    end

    // Happy Eyeballs straggler — clean up
    conn._decrement_inflight()
    conn._straggler_cleanup(event)

  fun ref send(conn: _TCPConnection ref,
    data: (ByteSeq | ByteSeqIter))
    : SendResult
  =>
    SendErrorNotConnected

  fun ref close(conn: _TCPConnection ref) =>
    None

  fun ref hard_close(conn: _TCPConnection ref, cause: _HardCloseCause) =>
    None

  fun ref start_tls(conn: _TCPConnection ref,
    ssl_ctx: SSLContext val,
    host: String)
    : (None | StartTLSError)
  =>
    StartTLSNotConnected

  fun ref drained(conn: _TCPConnection ref) => None

  fun ref read_again(conn: _TCPConnection ref) =>
    None

  fun ref ssl_handshake_complete(conn: _TCPConnection ref,
    s: EitherLifecycleEventReceiver ref)
  =>
    _Unreachable()

  fun is_closed(): Bool => true
  fun sends_allowed(): Bool => false