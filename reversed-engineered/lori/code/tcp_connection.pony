use "collections"
use "net"

/// TCP Connection
///
/// The TCP connection: all connection state and I/O, including SSL. A
/// TCPConnectionActor owns one and delegates to it.
///
/// BUG PREVENTION DESIGN:
///
/// 1. State Machine Pattern
///    - Each lifecycle phase has its own state class
///    - Operations dispatch through state, preventing invalid operations
///    - Example: send() in _ClientConnecting returns SendErrorNotConnected
///
/// 2. Happy Eyeballs Straggler Cleanup
///    - Track all inflight connection events
///    - When winner is chosen, clean up losers
///    - Prevents fd leaks and stale events
///
/// 3. Send Token Tracking
///    - Each send() gets a unique token
///    - Token fires exactly one terminal callback (_on_sent or _on_send_failed)
///    - Prevents application from losing track of pending sends
///
/// 4. Graceful vs Hard Close
///    - Graceful: drain pending writes, send close_notify (SSL), then FIN
///    - Hard: immediate teardown, fail all pending sends
///    - Prevents data loss on graceful close
///
/// 5. SSL Integration
///    - SSL handshake happens before _on_connected fires
///    - Application can't send plaintext data during handshake
///    - Close notify sent before FIN on graceful SSL close
///
/// 6. Idle Timeout
///    - Per-connection timer, not shared Timers actor
///    - Avoids muting-livelock problem under backpressure
///    - Timer resets on every successful I/O operation
///
/// 7. Read Yielding
///    - Applications return ReadAction from _on_received
///    - YieldReading lets other actors run
///    - Prevents one connection from monopolizing scheduler
///
/// 8. Read Buffer Management
///    - Separate buffer_until and buffer_size constraints
///    - Automatic shrink-back to minimum when empty
///    - Prevents buffer from growing unbounded
class _TCPConnection
  var _tcp: TCPBackend = RuntimeBackend
  var _state: _ConnectionState ref = _ConnectionNone
  
  // Socket and event
  var _fd: U32 = -1
  var _event: AsioEventID = AsioEvent.none()
  
  // Connection state flags
  var _shutdown: Bool = false
  var _throttled: Bool = false
  var _readable: Bool = false
  var _writeable: Bool = false
  var _muted: Bool = false
  
  // Happy Eyeballs tracking
  var _inflight_connections: U32 = 0
  var _had_inflight: Bool = false
  
  // Lifecycle receiver
  let _lifecycle_event_receiver: (ClientLifecycleEventReceiver ref | ServerLifecycleEventReceiver ref | None)
  let _enclosing: (TCPConnectionActor ref | None)
  
  // Write queue
  embed _pending: _PendingWrites = _PendingWrites
  var _read_buffer: Array[U8] iso = recover Array[U8] end
  var _bytes_in_read_buffer: USize = 0
  var _read_buffer_size: USize = 16384
  var _read_buffer_min: USize = 16384
  var _buffer_until: (BufferSize | Streaming) = Streaming
  
  // Send token tracking
  var _next_token_id: USize = 0
  embed _pending_tokens: List[(USize, SendToken)] = _pending_tokens.create()
  var _cumulative_enqueued: USize = 0
  var _cumulative_sent: USize = 0
  
  // SSL state
  var _ssl: _TLSState = _NoTLS
  var _close_notify_pending: Bool = false
  
  // Timers
  var _timer_event: AsioEventID = AsioEvent.none()
  var _idle_timeout_nsec: U64 = 0
  var _connect_timer_event: AsioEventID = AsioEvent.none()
  var _connect_timeout_nsec: U64 = 0
  var _user_timer_event: AsioEventID = AsioEvent.none()
  var _next_timer_id: USize = 0
  var _user_timer_token: (TimerToken | None) = None
  
  // Client startup state
  var _host: String = ""
  var _port: String = ""
  var _from: String = ""
  var _ip_version: IPVersion = DualStack
  
  // Spawner tracking
  var _spawned_by: (TCPListenerActor ref | None) = None

  fun ref _tcp_ops(): TCPBackend =>
    """
    The TCP operations backend for this connection, used by state classes
    that need to call receive.
    """
    _tcp

  new client(auth: TCPConnectAuth,
    host: String,
    port: String,
    from: String,
    enclosing: TCPConnectionActor ref,
    ler: ClientLifecycleEventReceiver ref,
    connection_timeout: (ConnectionTimeout | None) = None)
  =>
    """
    Create a client-side plaintext connection.
    
    BUG PREVENTION: connection_timeout bounds the TCP Happy Eyeballs phase.
    If the timeout fires before _on_connected, the connection fails with
    ConnectionFailedTimeout.
    """
    _lifecycle_event_receiver = ler
    _enclosing = enclosing
    _host = host
    _port = port
    _from = from
    match connection_timeout
    | let ct: ConnectionTimeout => _connect_timeout_nsec = ct() * 1_000_000
    end
    
    _resize_read_buffer_if_needed()
    
    enclosing._finish_initialization()

  new server(auth: TCPServerAuth,
    fd': U32,
    enclosing: TCPConnectionActor ref,
    ler: ServerLifecycleEventReceiver ref)
  =>
    """
    Create a server-side plaintext connection from an accepted socket fd'.
    """
    _fd = fd'
    _lifecycle_event_receiver = ler
    _enclosing = enclosing
    
    _resize_read_buffer_if_needed()
    
    enclosing._finish_initialization()

  new ssl_client(auth: TCPConnectAuth,
    ssl_ctx: SSLContext val,
    host: String,
    port: String,
    from: String,
    enclosing: TCPConnectionActor ref,
    ler: ClientLifecycleEventReceiver ref,
    connection_timeout: (ConnectionTimeout | None) = None)
  =>
    """
    Create a client-side SSL connection.
    
    BUG PREVENTION: The SSL session is created from the provided SSLContext.
    If session creation fails, the connection reports failure asynchronously
    via _on_connection_failure(ConnectionFailedSSL).
    """
    _lifecycle_event_receiver = ler
    _enclosing = enclosing
    _host = host
    _port = port
    _from = from
    match connection_timeout
    | let ct: ConnectionTimeout => _connect_timeout_nsec = ct() * 1_000_000
    end
    
    _ssl = _MakeTLS.client(ssl_ctx, host)
    
    _resize_read_buffer_if_needed()
    
    enclosing._finish_initialization()

  new ssl_server(auth: TCPServerAuth,
    ssl_ctx: SSLContext val,
    fd': U32,
    enclosing: TCPConnectionActor ref,
    ler: ServerLifecycleEventReceiver ref)
  =>
    """
    Create a server-side SSL connection.
    
    BUG PREVENTION: The SSL session is created from the provided SSLContext.
    If session creation fails, the connection reports failure asynchronously
    via _on_start_failure(StartFailedSSL) and closes the fd.
    """
    _fd = fd'
    _lifecycle_event_receiver = ler
    _enclosing = enclosing
    
    _ssl = _MakeTLS.server(ssl_ctx)
    
    _resize_read_buffer_if_needed()
    
    enclosing._finish_initialization()

  new none() =>
    """
    A placeholder connection for the actor's field before real initialization.
    """
    _enclosing = None
    _lifecycle_event_receiver = None

  fun ref send(data: (ByteSeq | ByteSeqIter)): SendResult =>
    """
    Send data on this connection.
    
    BUG PREVENTION: Each send gets a unique token that fires exactly one
    terminal callback. Prevents application from losing track of pending sends.
    
    Token lifecycle:
    1. send() returns SendAccepted and fires _on_send_accepted(token, data)
    2. When bytes reach OS: _on_sent(token) fires
    3. If connection lost: _on_send_failed(token) fires
    
    Graceful close() sends queued data, so those sends fire _on_sent.
    Hard close() fails unsent data, so those sends fire _on_send_failed.
    """
    _state.send(this, data)

  fun ref _do_send(data: (ByteSeq | ByteSeqIter)): SendResult =>
    """
    Internal send implementation.
    
    BUG PREVENTION: Record token BEFORE flush, so flush can't lose the token.
    The flush can end the connection, but a token already on _pending_tokens
    gets its callback either way.
    """
    if not _writeable then
      return SendErrorNotWriteable
    end
    
    // Enqueue the data
    match \exhaustive\ _ssl
    | let tls: _TLS =>
      match \exhaustive\ data
      | let d: ByteSeq =>
        try tls.session.write(d)? else return SendErrorNotWriteable end
      | let d: ByteSeqIter =>
        for v in d.values() do
          try tls.session.write(v)? else return SendErrorNotWriteable end
        end
      end
      _ssl_enqueue_sends()
    | _TLSDisposed | _TLSFailed =>
      _Unreachable()
      return SendErrorNotConnected
    | _NoTLS =>
      match \exhaustive\ data
      | let d: ByteSeq =>
        _enqueue(d)
      | let d: ByteSeqIter =>
        for v in d.values() do
          _enqueue(v)
        end
      end
    end
    
    // Queue token BEFORE flush
    _next_token_id = _next_token_id + 1
    let token = SendToken._create(_next_token_id)
    _pending_tokens.push((_cumulative_enqueued, token))
    
    // Fire _on_send_accepted before flush
    _fire_on_send_accepted(token, data)
    
    // Now flush
    _send_pending_writes()
    
    SendAccepted

  fun ref _enqueue(data: ByteSeq) =>
    """
    Add buffer to pending write queue without flushing.
    
    BUG PREVENTION: Check is_closed() to prevent enqueuing on closed connections.
    """
    if data.size() == 0 then return end
    if not is_closed() then
      _pending.push(data)
      _cumulative_enqueued = _cumulative_enqueued + data.size()
    end

  fun ref _send_pending_writes() =>
    """
    Flush pending writes using sendv.
    
    BUG PREVENTION: Handle partial writes and backpressure correctly.
    Partial writes apply backpressure and leave rest queued.
    Socket errors trigger hard close.
    
    Runs application code (_on_sent, _on_throttled) which can close connection.
    """
    let writev_batch_size: USize = _tcp.writev_max().usize()
    var wrote_bytes: Bool = false
    
    while _writeable and (_pending.total() > 0) do
      try
        let num_to_send: USize = _pending.size().min(writev_batch_size)
        let bytes_to_send: USize = _pending.prefix_total(num_to_send)
        
        match \exhaustive\ _tcp.sendv(
          _event, _pending.buffers(), 0, num_to_send, _pending.first_offset())?
        | (SocketResultOk, let len: USize) =>
          if len > 0 then wrote_bytes = true end
          if len < bytes_to_send then
            _manage_pending_buffer(len)
            _apply_backpressure()
          else
            _manage_pending_buffer(bytes_to_send)
          end
        | (SocketResultRetry, _) =>
          _apply_backpressure()
        | (SocketResultError, _) => error
        end
      else
        // Error - fire completed sends, then hard close
        _fire_completed_sends()
        hard_close()
        return
      end
    end
    
    // Reset idle timer on successful write
    if wrote_bytes then
      _reset_idle_timer()
    end
    
    // Fire _on_sent for completed sends
    _fire_completed_sends()
    
    // If queue empty, release backpressure and notify state
    if _pending.total() == 0 then
      _release_backpressure()
      _state.drained(this)
    end

  fun ref _manage_pending_buffer(bytes_sent: USize) =>
    """
    Account for bytes sent from head of pending queue.
    
    BUG PREVENTION: Keep _cumulative_sent and _pending in sync. Both track
    the same bytes for different purposes.
    """
    _cumulative_sent = _cumulative_sent + bytes_sent
    _pending.sent(bytes_sent)

  fun ref _fire_completed_sends() =>
    """
    Fire _on_sent for sends whose bytes have reached the OS.
    
    BUG PREVENTION: Fire in send order. Reset counters when queue fully drained
    to prevent overflow on long-lived connections.
    """
    try
      while _pending_tokens.size() > 0 do
        (let offset, let token) = _pending_tokens(0)?
        if offset > _cumulative_sent then break end
        _pending_tokens.shift()?
        _fire_on_sent(token)
      end
    else
      _Unreachable()
    end
    
    // Reset counters when fully drained
    if (_pending_tokens.size() == 0) and (_pending.total() == 0) then
      _cumulative_enqueued = 0
      _cumulative_sent = 0
    end

  fun ref _apply_backpressure() =>
    """
    Apply backpressure when send buffer is full.
    
    BUG PREVENTION: Fire _on_sent for completed sends BEFORE _on_throttled.
    Application needs to know what got through before it's told to slow down.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      if not _throttled then
        _throttled = true
        _set_unwriteable()
        PonyAsio.resubscribe_write(_event)
        
        // Fire completed sends first
        _fire_completed_sends()
        
        // Re-check _throttled - _on_sent can hard_close which clears it
        if _throttled then
          s._on_throttled()
        end
      end
    | None =>
      _Unreachable()
    end

  fun ref _release_backpressure() =>
    """
    Release backpressure when send buffer has space.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      if _throttled then
        _throttled = false
        s._on_unthrottled()
      end
    | None =>
      _Unreachable()
    end

  fun ref close() =>
    """
    Gracefully close connection.
    
    BUG PREVENTION: Graceful close drains pending writes before sending FIN.
    On muted connections, this becomes a hard close (can't deliver held data).
    """
    if _muted then
      hard_close()
    else
      _state.close(this)
    end

  fun ref hard_close() =>
    """
    Hard close immediately.
    
    BUG PREVENTION: Hard close fires _on_send_failed for all pending sends.
    Application learns exactly which sends made it and which didn't.
    """
    _hard_close(_UnspecifiedCause)

  fun ref _hard_close(cause: _HardCloseCause) =>
    """
    Hard close, saying why. The caller that knows the cause passes it; the
    state decides which failure callback it becomes.
    """
    _state.hard_close(this, cause)

  fun ref _hard_close_connected() =>
    """
    Hard close for established connection.
    
    BUG PREVENTION: Split pending queue on completion test. Sends that
    reached OS fire _on_sent, rest fire _on_send_failed. Shows application
    how far data got.
    """
    _state = _Closed
    _hard_close_cleanup()
    
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref => s._on_closed()
    | None => _Unreachable()
    end
    
    _spawner_notification()

  fun ref _hard_close_connecting(cause: _HardCloseCause) =>
    """
    Hard close during connecting phase.
    
    BUG PREVENTION: Fire appropriate failure callback based on what failed.
    DNS failure vs TCP failure vs timeout have different recovery strategies.
    """
    _state = _Closed
    _dispose_tls()
    match _lifecycle_event_receiver
    | let c: ClientLifecycleEventReceiver ref =>
      let reason =
        match cause
        | _ConnectTimerFailed => ConnectionFailedTimerError
        | _ConnectTimedOut => ConnectionFailedTimeout
        else
          if _had_inflight then
            ConnectionFailedTCP
          else
            ConnectionFailedDNS
          end
        end
      c._on_connection_failure(reason)
    end
    _cancel_idle_timer()
    _cancel_connect_timer()
    _cancel_user_timer()

  fun ref _hard_close_ssl_handshaking(cause: _HardCloseCause) =>
    """
    Hard close during initial SSL handshake.
    
    BUG PREVENTION: Fire _on_connection_failure (client) or _on_start_failure
    (server) since application was never notified of connection.
    """
    _state = _Closed
    _hard_close_cleanup()
    
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      match \exhaustive\ s
      | let c: ClientLifecycleEventReceiver ref =>
        let reason =
          match cause
          | _ConnectTimerFailed => ConnectionFailedTimerError
          | _ConnectTimedOut => ConnectionFailedTimeout
          else ConnectionFailedSSL
          end
        c._on_connection_failure(reason)
      | let srv: ServerLifecycleEventReceiver ref =>
        srv._on_start_failure(StartFailedSSL)
      end
    | None => _Unreachable()
    end
    
    _spawner_notification()

  fun ref _hard_close_tls_upgrading(cause: _HardCloseCause) =>
    """
    Hard close during STARTTLS upgrade.
    
    BUG PREVENTION: Fire _on_tls_failure followed by _on_closed since
    application was already notified of plaintext connection.
    """
    _state = _Closed
    _hard_close_cleanup()
    
    let reason =
      match cause
      | _TLSAuthFailure => TLSAuthFailed
      else TLSGeneralError
      end
    
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_tls_failure(reason)
      s._on_closed()
    | None => _Unreachable()
    end
    
    _spawner_notification()

  fun ref _hard_close_cleanup() =>
    """
    Common teardown for hard-closing established connection.
    
    BUG PREVENTION: Order is load-bearing:
    1. Cancel inflight events before own-event unsubscribe
    2. Cancel timers before event unsubscribe  
    3. Dispose SSL after fd is released
    
    Split pending queue: sends that reached OS fire _on_sent, rest fire
    _on_send_failed. This shows application how far data got.
    """
    match _enclosing
    | let e: TCPConnectionActor ref =>
      try
        while _pending_tokens.size() > 0 do
          (let offset, let token) = _pending_tokens.shift()?
          if offset <= _cumulative_sent then
            _fire_on_sent(token)
          else
            e._notify_send_failed(token)
          end
        end
      else
        _Unreachable()
      end
    end
    
    _pending.clear()
    _cumulative_enqueued = 0
    _cumulative_sent = 0
    
    _cancel_idle_timer()
    _cancel_connect_timer()
    _cancel_user_timer()
    PonyAsio.unsubscribe(_event)
    _set_unreadable()
    _set_unwriteable()
    _bytes_in_read_buffer = 0
    _throttled = false
    _close_notify_pending = false
    
    _close_event_fd(_fd)
    _fd = -1
    
    _dispose_tls()

  fun ref _initiate_shutdown() =>
    """
    Send FIN to peer.
    
    BUG PREVENTION: Only send FIN when nothing left to send:
    - No inflight connection attempts
    - No queued writes
    - No pending TLS close_notify
    
    Idempotent - sends FIN at most once.
    """
    if _shutdown or
      (_inflight_connections > 0) or
      _has_pending_writes()
    then
      return
    end
    
    if _close_notify_pending then
      _set_unwriteable()
      PonyAsio.resubscribe_write(_event)
      return
    end
    
    _shutdown = true
    _tcp.shutdown(_fd)

  fun ref _close_notify_then_shutdown() =>
    """
    Send TLS close_notify and then TCP FIN.
    
    BUG PREVENTION: SSL_shutdown must happen AFTER write queue drains, not
    during close(). Otherwise buffered TLS records would be discarded.
    
    Push close_notify ciphertext directly onto queue, bypassing _enqueue()
    which would drop it since _Closing reports as closed.
    """
    if _close_notify_pending then
      _close_notify_pending = false
      match _ssl
      | let tls: _TLS =>
        tls.session.close()
        // Drain close_notify ciphertext
        while true do
          match \exhaustive\ tls.session.send()
          | let data: Array[U8] iso =>
            let s = data.size()
            _pending.push(consume data)
            _cumulative_enqueued = _cumulative_enqueued + s
          | None => break
          end
        end
        if _has_pending_writes() then
          _set_unwriteable()
          PonyAsio.resubscribe_write(_event)
          return
        end
      end
    end
    
    _initiate_shutdown()

  fun ref _mark_close_notify_pending() =>
    match _ssl
    | let _: _TLS => _close_notify_pending = true
    end

  fun ref _dispose_tls() =>
    """
    Dispose SSL session and record that it's gone.
    
    BUG PREVENTION: Only place that disposes session. _TLS means session is
    alive, _TLSDisposed means it's gone. Nothing else can take that away.
    """
    match _ssl
    | let tls: _TLS =>
      tls.session.dispose()
      _ssl = _TLSDisposed
    end

  fun ref _spawner_notification() =>
    """
    Notify spawning listener that connection closed.
    
    BUG PREVENTION: Only for server connections. Client connections don't
    have a spawner.
    """
    match _lifecycle_event_receiver
    | let e: ServerLifecycleEventReceiver ref =>
      match \exhaustive\ _spawned_by
      | let spawner: TCPListenerActor ref =>
        spawner._connection_closed()
        _spawned_by = None
      | None =>
        // It is possible that we didn't yet receive the message giving us
        // our spawner. Do nothing in that case.
        None
      end
    end

  fun ref _read() =>
    """
    Read loop - process buffered data and read from socket.
    
    BUG PREVENTION: 
    1. Check _muted before each read
    2. Yield after reading buffer's worth of data
    3. Handle ReadAction from _on_received
    4. Hard close on any error
    
    Single read loop prevents bugs from having two copies (mute, liveness check).
    """
    _reset_idle_timer()
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      try
        var total_bytes_read: USize = 0
        
        while _readable do
          if _muted then
            // Mute stops reading, but still flush protocol output
            _ssl_flush_sends()
            return
          end
          
          match \exhaustive\ _next_message()
          | let m: Array[U8] iso =>
            match \exhaustive\ s._on_received(consume m)
            | KeepReading => None
            | YieldReading =>
              _queue_read()
              return
            end
          | SSLClosed =>
            if _shutdown then
              // Both sides exchanged close_notify, tear down
              hard_close()
            else
              close()
              if not PonyAsio.get_disposable(_event) then
                _set_unreadable()
                PonyAsio.resubscribe_read(_event)
              end
            end
            return
          | SSLError =>
            hard_close()
            return
          | InvalidOperation =>
            _Unreachable()
            return
          | None =>
            // Flush protocol output (TLS 1.3 KeyUpdate, etc)
            _ssl_flush_sends()
            if _muted then return end
            
            // Yield after reading buffer's worth
            if total_bytes_read >= _read_buffer_size then
              _queue_read()
              return
            end
            
            match \exhaustive\ _fill(s)?
            | let n: USize => total_bytes_read = total_bytes_read + n
            | None => return
            end
          end
        end
      else
        hard_close()
      end
    | None =>
      _Unreachable()
    end

  fun ref _fill(s: EitherLifecycleEventReceiver ref): (USize | None) ? =>
    """
    Get more bytes off the socket.
    
    BUG PREVENTION:
    1. Resize read buffer if needed
    2. Check buffer has free space before reading
    3. For SSL, feed session and handle result
    
    Returns None when socket has nothing more (read interest re-armed).
    Raises error on peer close or unrecoverable socket error.
    """
    _resize_read_buffer_if_needed()
    
    let bytes_read =
      match \exhaustive\ _state.receive(
        this,
        _event,
        _read_buffer.cpointer(_bytes_in_read_buffer),
        _read_buffer.size() - _bytes_in_read_buffer)
      | (SocketResultOk, let n: USize) => n
      | (SocketResultRetry, _) =>
        _set_unreadable()
        PonyAsio.resubscribe_read(_event)
        return None
      | (SocketResultError, _) => error
      end
    
    _bytes_in_read_buffer = _bytes_in_read_buffer + bytes_read
    
    // For SSL, feed session
    match _ssl
    | let tls: _TLS =>
      let x = _read_buffer = recover Array[U8] end
      (let cipher, _read_buffer) = (consume x).chop(_bytes_in_read_buffer)
      _bytes_in_read_buffer = 0
      let ssl_result = tls.session.receive(consume cipher)
      _ssl_poll(s, ssl_result)
    end
    
    bytes_read

  fun ref _next_message():
    (Array[U8] iso^ | None | SSLClosed | SSLError | InvalidOperation)
  =>
    """
    Get next message for application.
    
    BUG PREVENTION: For SSL, session frames messages itself. For plaintext,
    chop from read buffer according to buffer_until.
    """
    match \exhaustive\ _ssl
    | let tls: _TLS =>
      tls.session.read(_user_buffer_until())
    | _TLSDisposed | _TLSFailed =>
      None
    | _NoTLS =>
      if not _there_is_buffered_read_data() then
        return None
      end
      
      let bytes_to_consume =
        match \exhaustive\ _buffer_until
        | let e: BufferSize => e()
        | Streaming => _bytes_in_read_buffer
        end
      
      let x = _read_buffer = recover Array[U8] end
      (let data', _read_buffer) = (consume x).chop(bytes_to_consume)
      _bytes_in_read_buffer = _bytes_in_read_buffer - bytes_to_consume
      consume data'
    end

  fun ref _ssl_poll(
    s: EitherLifecycleEventReceiver ref,
    result: SSLReceiveResult)
  =>
    """
    Handle SSL handshake completion and errors.
    
    BUG PREVENTION: Check result BEFORE flushing sends. If handshake failed,
    don't try to flush protocol output on a dead session.
    """
    match \exhaustive\ result
    | SSLAccepted => None
    | SSLReady =>
      _state.ssl_handshake_complete(this, s)
    | SSLAuthFail =>
      _hard_close(_TLSAuthFailure)
      return
    | SSLError =>
      hard_close()
      return
    | InvalidOperation =>
      _Unreachable()
      return
    end
    
    _ssl_flush_sends()

  fun ref _ssl_flush_sends() =>
    """
    Enqueue pending encrypted data and flush to wire.
    
    BUG PREVENTION: Check for live session before flushing. Callbacks can
    hard_close and dispose session.
    """
    match _ssl
    | let _: _TLS =>
      _ssl_enqueue_sends()
      _send_pending_writes()
    end

  fun ref _ssl_enqueue_sends() =>
    """
    Drain pending encrypted data from SSL session into write queue.
    """
    match _ssl
    | let tls: _TLS =>
      while true do
        match \exhaustive\ tls.session.send()
        | let data: Array[U8] iso =>
          _enqueue(consume data)
        | None => break
        end
      end
    end

  fun ref _dispatch_io_event(flags: U32) =>
    """
    Common I/O dispatch logic for socket events.
    
    BUG PREVENTION: Re-arm read and write interest on one-shot events to
    prevent deadlocks. Without this, a write-only event drops read interest
    and a backpressured write wedges.
    
    See issues #294, #296 for the deadlock this prevents.
    """
    if AsioEvent.errored(flags) then
      hard_close()
      return
    end
    
    if AsioEvent.writeable(flags) then
      _set_writeable()
      _send_pending_writes()
    end
    
    if AsioEvent.readable(flags) then
      _set_readable()
      _read()
    else
      // Re-arm reads if we have write interest
      // BUG PREVENTION: Without this, epoll drops read interest on write events
      if _writeable and not PonyAsio.get_disposable(_event) then
        PonyAsio.resubscribe_read(_event)
      end
    end
    
    // Re-arm write interest if throttled
    // BUG PREVENTION: Without this, backpressured writes wedge
    if _throttled and not PonyAsio.get_disposable(_event) then
      PonyAsio.resubscribe_write(_event)
    end

  fun ref _event_notify(event: AsioEventID, flags: U32) =>
    """
    Handle ASIO event notification.
    
    BUG PREVENTION: Explicit dispatch on event identity. Timer identity
    checks must come before socket event check, or timer events would be
    mistaken for socket events.
    """
    if event is _connect_timer_event then
      if AsioEvent.errored(flags) then
        _fire_connect_timer_error()
      else
        _fire_connect_timeout()
      end
    elseif event is _timer_event then
      if AsioEvent.errored(flags) then
        _fire_idle_timer_failure()
      else
        _fire_idle_timeout()
      end
    elseif event is _user_timer_event then
      if AsioEvent.errored(flags) then
        _fire_user_timer_failure()
      else
        _fire_user_timer()
      end
    elseif event is _event then
      _state.own_event(this, flags)
      if AsioEvent.disposable(flags) then
        PonyAsio.destroy(event)
        _event = AsioEvent.none()
      end
    else
      if AsioEvent.disposable(flags) then
        PonyAsio.destroy(event)
      elseif PonyAsio.get_disposable(event) then
        // Stale disposable notification for unsubscribed event - drop it
        None
      else
        _state.foreign_event(this, event, flags)
      end
    end

  fun ref _establish_connection(event: AsioEventID, fd: U32) =>
    """
    Promote a successful connection event to the connection's own event.
    
    BUG PREVENTION: Clean up all straggler events before starting I/O.
    Prevents stale events from corrupting connection state.
    """
    _event = event
    _fd = fd
    _set_writeable()
    _set_readable()
    
    match \exhaustive\ _ssl
    | let _: _TLS =>
      _state = _SSLHandshaking
      _ssl_flush_sends()
    | _TLSDisposed | _TLSFailed =>
      _Unreachable()
    | _NoTLS =>
      _state = _Open
      _arm_idle_timer()
      _cancel_connect_timer()
      match _lifecycle_event_receiver
      | let c: ClientLifecycleEventReceiver ref =>
        c._on_connected()
      end
    end
    
    _read()
    if _has_pending_writes() then
      _send_pending_writes()
    end

  fun ref _connecting_event_failed(event: AsioEventID, fd: U32) =>
    """
    Clean up a failed connection attempt.
    
    BUG PREVENTION: Unsubscribe event and close fd for each failed attempt.
    Prevents fd leaks when Happy Eyeballs has multiple attempts.
    """
    PonyAsio.unsubscribe(event)
    _close_event_fd(fd)
    _connecting_callback()

  fun ref _straggler_cleanup(event: AsioEventID) =>
    """
    Clean up a Happy Eyeballs straggler after winner is chosen.
    
    BUG PREVENTION: Unsubscribe and close fd for losers. Prevents stale
    events from delivering notifications for closed sockets.
    """
    PonyAsio.unsubscribe(event)
    _close_event_fd(PonyAsio.event_fd(event))

  fun ref _connecting_callback() =>
    """
    Notify application of connection attempt progress.
    
    BUG PREVENTION: Report inflight count so application knows how many
    attempts are still running.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let c: ClientLifecycleEventReceiver ref =>
      if _inflight_connections > 0 then
        c._on_connecting(_inflight_connections)
      else
        hard_close()
      end
    | let s: ServerLifecycleEventReceiver ref =>
      _Unreachable()
    | None =>
      _Unreachable()
    end

  fun ref _register_spawner(listener: TCPListenerActor ref) =>
    if _spawned_by is None then
      if not _state.is_closed() then
        // We were connected by the time the spawner was registered,
        // so, let's let it know we were connected
        _spawned_by = listener
      else
        // We were closed by the time the spawner was registered,
        // so, let's let it know we were closed, And leave our "spawned by" as
        // None.
        listener._connection_closed()
      end
    else
      _Unreachable()
    end

  fun ref _finish_initialization() =>
    """
    Finish initialization after the constructor has run.
    
    BUG PREVENTION: This is a self→self behavior queued during the constructor.
    dispose() comes from an external actor. Different senders have no ordering
    guarantee, so dispose() can race ahead. The _finish_initialization method
    checks for that and skips initialization if the connection is already closed.
    """
    match _state
    | let _: _Closed => return
    end
    
    match \exhaustive\ _lifecycle_event_receiver
    | let s: ServerLifecycleEventReceiver ref =>
      _complete_server_initialization(s)
    | let c: ClientLifecycleEventReceiver ref =>
      _complete_client_initialization(c)
    | None =>
      _Unreachable()
    end

  fun ref _complete_client_initialization(
    s: ClientLifecycleEventReceiver ref)
  =>
    if _ssl is _TLSFailed then
      _state = _Closed
      s._on_connection_failure(ConnectionFailedSSL)
      return
    end
    
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      _state = _ClientConnecting
      
      _inflight_connections =
        _tcp.connect(
          e, _host, _port, _from, AsioEvent.read_write_oneshot()
          where ip_version = _ip_version)
      _had_inflight = _inflight_connections > 0
      if _had_inflight then
        _arm_connect_timer()
      end
      _connecting_callback()
    | None =>
      _Unreachable()
    end

  fun ref _complete_server_initialization(
    s: ServerLifecycleEventReceiver ref)
  =>
    if _ssl is _TLSFailed then
      // Raw fd: no ASIO event has been created for it yet (that happens below,
      // after this early return), so close it directly on every platform.
      _tcp.close(_fd)
      _fd = -1
      _state = _Closed
      s._on_start_failure(StartFailedSSL)
      return
    end
    
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      _event = PonyAsio.create_event(e, _fd)
      _set_readable()
      _set_writeable()
      
      match \exhaustive\ _ssl
      | let _: _TLS =>
        _state = _SSLHandshaking
        _ssl_flush_sends()
      | _TLSDisposed | _TLSFailed =>
        _Unreachable()
      | _NoTLS =>
        _state = _Open
        _arm_idle_timer()
        s._on_started()
      end
      
      _queue_read()
    | None =>
      _Unreachable()
    end

  fun ref mute() =>
    """
    Temporarily suspend reading.
    
    BUG PREVENTION: Mute stops reading but doesn't hold write side. Protocol
    output (TLS KeyUpdate) still goes out. Mute lasts until unmute().
    """
    _muted = true

  fun ref unmute() =>
    """
    Resume reading after mute.
    
    BUG PREVENTION: Resume on later turn, not during this call. Data held
    since mute is delivered before anything read afterward.
    """
    _muted = false
    _set_readable()
    _queue_read()

  fun ref idle_timeout(duration: (IdleTimeout | None)) =>
    """
    Set or disable idle timeout.
    
    BUG PREVENTION: Per-connection timer, not shared Timers actor. Avoids
    muting-livelock problem under backpressure.
    
    Timer resets on every successful send or receive.
    """
    _state.idle_timeout(this, duration)

  fun ref set_timer(duration: TimerDuration): (TimerToken | SetTimerError) =>
    """
    Create a one-shot timer that fires _on_timer() after the configured duration.
    
    BUG PREVENTION: Only one user timer can be active at a time. Setting a timer
    while one is already active returns SetTimerAlreadyActive. This prevents
    silent token invalidation.
    """
    _state.set_timer(this, duration)

  fun ref cancel_timer(token: TimerToken) =>
    """
    Cancel an active timer. No-op if the token doesn't match the active timer.
    """
    match _user_timer_token
    | let t: TimerToken if t == token =>
      PonyAsio.unsubscribe(_user_timer_event)
      _user_timer_event = AsioEvent.none()
      _user_timer_token = None
    end

  fun is_closed(): Bool =>
    """
    Returns whether the connection is closed or closing.
    """
    _state.is_closed()

  fun is_writeable(): Bool =>
    """
    Returns whether the socket can currently send.
    """
    _state.sends_allowed() and _writeable

  fun ref start_tls(ssl_ctx: SSLContext val, host: String = ""):
    (None | StartTLSError)
  =>
    """
    Initiate a TLS handshake on an established plaintext connection.
    
    BUG PREVENTION: The read buffer check prevents a man-in-the-middle from
    injecting pre-TLS data that the application would process as post-TLS
    (CVE-2021-23222).
    """
    _state.start_tls(this, ssl_ctx, host)

  fun ref _do_start_tls(ssl_ctx: SSLContext val, host: String):
    (None | StartTLSError)
  =>
    match _ssl
    | _NoTLS => None
    else
      return StartTLSAlreadyTLS
    end
    
    if _muted or (_bytes_in_read_buffer > 0) or _has_pending_writes() then
      return StartTLSNotReady
    end
    
    let ssl =
      try
        match \exhaustive\ _lifecycle_event_receiver
        | let _: ClientLifecycleEventReceiver ref =>
          ssl_ctx.client(host)?
        | let _: ServerLifecycleEventReceiver ref =>
          ssl_ctx.server()?
        | None =>
          _Unreachable()
          return StartTLSSessionFailed
        end
      else
        return StartTLSSessionFailed
      end
    
    _ssl = _TLS(consume ssl)
    _state = _TLSUpgrading
    _ssl_flush_sends()
    None

  fun ref read_again() =>
    _state.read_again(this)

  fun ref _do_read_again() =>
    _read()

  fun ref _set_state(state: _ConnectionState ref) =>
    _state = state

  fun ref _decrement_inflight(): U32 =>
    _inflight_connections = _inflight_connections - 1
    _inflight_connections

  fun ref _set_readable() =>
    _readable = true
    PonyAsio.set_readable(_event)

  fun ref _set_unreadable() =>
    _readable = false
    PonyAsio.set_unreadable(_event)

  fun ref _set_writeable() =>
    _writeable = true
    PonyAsio.set_writeable(_event)
    _release_backpressure()

  fun ref _set_unwriteable() =>
    _writeable = false
    PonyAsio.set_unwriteable(_event)

  fun ref _queue_read() =>
    """
    Schedule reading to resume in later turn.
    
    BUG PREVENTION: Use behavior to break out of current call stack. Prevents
    stack overflow from nested read calls.
    """
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      e._read_again()
    | None =>
      _Unreachable()
    end

  fun ref _arm_idle_timer() =>
    """
    Create the ASIO timer event for idle timeout.
    
    BUG PREVENTION: Idempotent - if timer already exists, no-op. Prevents
    ASIO timer event leaks from double-arm scenarios.
    """
    if _idle_timeout_nsec == 0 then return end
    if not _timer_event.is_null() then return end
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      _timer_event = PonyAsio.create_timer_event(e, _idle_timeout_nsec)
    | None =>
      _Unreachable()
    end

  fun ref _reset_idle_timer() =>
    """
    Reset the idle timer to the configured duration.
    
    BUG PREVENTION: Only reset existing timer, don't create one. Timer is
    created when connection establishes.
    """
    if not _timer_event.is_null() then
      PonyAsio.set_timer(_timer_event, _idle_timeout_nsec)
    end

  fun ref _cancel_idle_timer() =>
    """
    Cancel the idle timer.
    
    BUG PREVENTION: Unsubscribe and clear event immediately. Stale disposable
    notifications no longer match _timer_event and are destroyed by _event_notify.
    """
    if not _timer_event.is_null() then
      PonyAsio.unsubscribe(_timer_event)
      _timer_event = AsioEvent.none()
      _idle_timeout_nsec = 0
    end

  fun ref _fire_idle_timeout() =>
    _state.fire_idle_timeout(this)

  fun ref _dispatch_idle_timeout() =>
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_idle_timeout()
    | None =>
      _Unreachable()
    end

  fun ref _rearm_idle_timer_if_configured() =>
    if _idle_timeout_nsec > 0 then
      _reset_idle_timer()
    end

  fun ref _fire_idle_timer_failure() =>
    """
    The idle timer's ASIO subscription failed.
    
    BUG PREVENTION: Cancel timer before dispatch. Callback can re-arm without
    hitting idempotency guard in _arm_idle_timer.
    """
    _cancel_idle_timer()
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_idle_timer_failure()
    | None =>
      _Unreachable()
    end

  fun ref _arm_connect_timer() =>
    """
    Create the ASIO timer event for the connect timeout.
    
    BUG PREVENTION: Only arm if timeout configured. No-op when disabled.
    """
    if _connect_timeout_nsec == 0 then return end
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      _connect_timer_event =
        PonyAsio.create_timer_event(e, _connect_timeout_nsec)
    | None =>
      _Unreachable()
    end

  fun ref _cancel_connect_timer() =>
    """
    Cancel the connect timeout timer.
    """
    if not _connect_timer_event.is_null() then
      PonyAsio.unsubscribe(_connect_timer_event)
      _connect_timer_event = AsioEvent.none()
      _connect_timeout_nsec = 0
    end

  fun ref _fire_connect_timeout() =>
    """
    The connect timeout has fired.
    
    BUG PREVENTION: Cancel timer and hard close with ConnectionFailedTimeout.
    Application can retry or fail.
    """
    _cancel_connect_timer()
    _hard_close(_ConnectTimedOut)

  fun ref _fire_connect_timer_error() =>
    """
    The connect timer's ASIO subscription failed.
    """
    _cancel_connect_timer()
    _hard_close(_ConnectTimerFailed)

  fun ref _fire_user_timer() =>
    """
    User timer fired.
    
    BUG PREVENTION: Clear token and event before callback. Callback can
    create new timer without hitting SetTimerAlreadyActive guard.
    """
    let token = _user_timer_token
    _user_timer_token = None
    PonyAsio.unsubscribe(_user_timer_event)
    _user_timer_event = AsioEvent.none()
    match \exhaustive\ (token, _lifecycle_event_receiver)
    | (let t: TimerToken, let s: EitherLifecycleEventReceiver ref) =>
      s._on_timer(t)
    | (None, _) =>
      _Unreachable()
    | (_, None) =>
      _Unreachable()
    end

  fun ref _fire_user_timer_failure() =>
    """
    The user timer's ASIO subscription failed.
    
    BUG PREVENTION: Cancel timer before dispatch. Callback can create new timer.
    """
    _cancel_user_timer()
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_timer_failure()
    | None =>
      _Unreachable()
    end

  fun ref _cancel_user_timer() =>
    """
    Cancel the user timer without firing callback.
    """
    if not _user_timer_event.is_null() then
      PonyAsio.unsubscribe(_user_timer_event)
      _user_timer_event = AsioEvent.none()
      _user_timer_token = None
    end

  fun ref _do_set_timer(duration: TimerDuration):
    (TimerToken | SetTimerError)
  =>
    if _user_timer_token isnt None then return SetTimerAlreadyActive end
    
    let nsec = duration() * 1_000_000
    match \exhaustive\ _enclosing
    | let e: TCPConnectionActor ref =>
      _user_timer_event = PonyAsio.create_timer_event(e, nsec)
    | None =>
      _Unreachable()
    end
    let token = TimerToken._create(_next_timer_id = _next_timer_id + 1)
    _user_timer_token = token
    token

  fun ref _there_is_buffered_read_data(): Bool =>
    match \exhaustive\ _tcp_buffer_until()
    | let e: BufferSize => _bytes_in_read_buffer >= e()
    | Streaming => _bytes_in_read_buffer > 0
    end

  fun ref _resize_read_buffer_if_needed() =>
    """
    Resize read buffer if smaller than buffer-until threshold, or shrink
    back to minimum when empty and oversized.
    
    BUG PREVENTION: Automatic resize prevents buffer from growing unbounded.
    Shrink-back saves memory when buffer is empty.
    """
    let needs_grow =
      match \exhaustive\ _tcp_buffer_until()
      | let e: BufferSize => _read_buffer.size() <= e()
      | Streaming => _read_buffer.size() == 0
      end
    
    if needs_grow then
      _read_buffer.undefined(_read_buffer_size)
    elseif (_bytes_in_read_buffer == 0) and
      (_read_buffer_size > _read_buffer_min)
    then
      _read_buffer_size = _read_buffer_min
      _read_buffer =
        recover iso
          Array[U8](_read_buffer_size) .> undefined(_read_buffer_size)
        end
    end

  fun _tcp_buffer_until(): (BufferSize | Streaming) =>
    """
    The buffer-until value for the TCP read layer.
    
    BUG PREVENTION: For SSL, return Streaming because SSL record framing
    doesn't align with application framing. TCP layer reads all data and
    lets SSL session frame it.
    """
    match _ssl
    | _NoTLS => _buffer_until
    else
      Streaming
    end

  fun ref _has_pending_writes(): Bool =>
    _pending.total() > 0

  fun ref _close_raw_fd() =>
    """
    Close the connection's fd directly, bypassing _close_event_fd. For use
    when no ASIO event was ever created for this fd.
    """
    _tcp.close(_fd)
    _fd = -1

  fun ref _close_event_fd(fd: U32) =>
    """
    Close the fd backing a subscribed event.
    
    BUG PREVENTION: On POSIX, stdlib owns the close. On Windows, readiness
    backend owns it (closed when deferred REMOVE is seen). Closing here on
    Windows would strand disposal handshake.
    """
    ifdef not windows then
      _tcp.close(fd)
    end

  fun _is_socket_connected(fd: U32): Bool =>
    (let errno: U32, let value: U32) = _OSSocket.get_so_error(fd)
    (errno == 0) and (value == 0)

  fun ref _fire_on_send_accepted(token: SendToken, data: (ByteSeq | ByteSeqIter)) =>
    """
    Dispatch _on_send_accepted to the lifecycle event receiver.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_send_accepted(token, data)
    | None =>
      _Unreachable()
    end

  fun ref _fire_on_sent(token: SendToken) =>
    """
    Dispatch _on_sent to the lifecycle event receiver.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_sent(token)
    | None =>
      _Unreachable()
    end

  fun ref _fire_on_send_failed(token: SendToken) =>
    """
    Dispatch _on_send_failed to the lifecycle event receiver.
    """
    match \exhaustive\ _lifecycle_event_receiver
    | let s: EitherLifecycleEventReceiver ref =>
      s._on_send_failed(token)
    | None =>
      _Unreachable()
    end

  fun _do_getsockopt(level: I32,
    option_name: I32,
    option_max_size: USize)
    : (U32, Array[U8] iso^)
  =>
    _OSSocket.getsockopt(_fd, level, option_name, option_max_size)

  fun _do_getsockopt_u32(level: I32, option_name: I32): (U32, U32) =>
    _OSSocket.getsockopt_u32(_fd, level, option_name)

  fun _do_setsockopt(level: I32, option_name: I32, option: Array[U8]): U32 =>
    _OSSocket.setsockopt(_fd, level, option_name, option)

  fun _do_setsockopt_u32(level: I32, option_name: I32, option: U32): U32 =>
    _OSSocket.setsockopt_u32(_fd, level, option_name, option)