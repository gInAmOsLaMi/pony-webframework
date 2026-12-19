use "net"

/// Client Lifecycle Event Receiver
///
/// Application-level callbacks for client-side TCP connections.
/// One receiver per connection, no chaining.
///
/// BUG PREVENTION: _on_connection_failure has no default implementation,
/// forcing the application to handle connection failures. Ignoring a failed
/// connection is never correct.
trait ClientLifecycleEventReceiver
  fun ref _connection(): _TCPConnection

  fun ref _on_connecting(inflight_connections: U32) =>
    """
    Called if name resolution succeeded and we are now waiting for a connection
    to the server to succeed. The count is the number of connections we're trying.
    """
    None

  fun ref _on_connected() =>
    """
    Called when a connection is ready for application data.
    """
    None

  fun ref _on_connection_failure(reason: ConnectionFailureReason)
    """
    Called when a connection fails to open. For SSL connections, this is also
    called when the SSL handshake fails before _on_connected would have been
    delivered, since the application was never notified of the connection.
    """

  fun ref _on_closed() =>
    """
    Called when the connection is closed.
    """
    None

  fun ref _on_received(data: Array[U8] iso): ReadAction =>
    """
    Called each time data is received on this connection.
    Return KeepReading to let the read loop take the next message, or
    YieldReading to stop after this one and give other actors a turn.
    """
    KeepReading

  fun ref _on_throttled() =>
    """
    Called when we start experiencing backpressure.
    """
    None

  fun ref _on_unthrottled() =>
    """
    Called when backpressure is released.
    """
    None

  fun ref _on_send_accepted(token: SendToken, data: (ByteSeq | ByteSeqIter)) =>
    """
    Called once for each send() the connection accepts, from inside that send()
    and before the bytes are written.
    """
    None

  fun ref _on_sent(token: SendToken) =>
    """
    Called when the bytes from an accepted send() have been handed to the OS.
    """
    None

  fun ref _on_send_failed(token: SendToken) =>
    """
    Called when the bytes from an accepted send() could not be handed to the OS
    because the connection was lost or hard-closed first.
    """
    None

  fun ref _on_tls_ready() =>
    """
    Called when a TLS handshake initiated by start_tls() completes successfully.
    """
    None

  fun ref _on_tls_failure(reason: TLSFailureReason) =>
    """
    Called when a TLS handshake initiated by start_tls() fails.
    """
    None

  fun ref _on_idle_timeout() =>
    """
    Called when no successful send or receive has occurred for the configured duration.
    """
    None

  fun ref _on_idle_timer_failure() =>
    """
    Called when the idle timer's ASIO event subscription fails.
    """
    None

  fun ref _on_timer(token: TimerToken) =>
    """
    Called when a one-shot timer created by set_timer() fires.
    """
    None

  fun ref _on_timer_failure() =>
    """
    Called when the user timer's ASIO event subscription fails.
    """
    None

/// Server Lifecycle Event Receiver
///
/// Application-level callbacks for server-side TCP connections.
/// One receiver per connection, no chaining.
///
/// BUG PREVENTION: _on_start_failure has no default implementation, forcing
/// the application to handle server-side connection failures.
trait ServerLifecycleEventReceiver
  fun ref _connection(): _TCPConnection

  fun ref _on_started() =>
    """
    Called when a server connection is ready for application data.
    """
    None

  fun ref _on_closed() =>
    """
    Called when the connection is closed.
    """
    None

  fun ref _on_received(data: Array[U8] iso): ReadAction =>
    """
    Called each time data is received on this connection.
    """
    KeepReading

  fun ref _on_throttled() =>
    """
    Called when we start experiencing backpressure.
    """
    None

  fun ref _on_unthrottled() =>
    """
    Called when backpressure is released.
    """
    None

  fun ref _on_send_accepted(token: SendToken, data: (ByteSeq | ByteSeqIter)) =>
    """
    Called once for each send() the connection accepts.
    """
    None

  fun ref _on_sent(token: SendToken) =>
    """
    Called when the bytes from an accepted send() have been handed to the OS.
    """
    None

  fun ref _on_send_failed(token: SendToken) =>
    """
    Called when the bytes from an accepted send() could not be handed to the OS.
    """
    None

  fun ref _on_start_failure(reason: StartFailureReason)
    """
    Called when a server connection fails to start. This covers failures that
    occur before _on_started would have fired, such as an SSL handshake failure.
    """

  fun ref _on_tls_ready() =>
    """
    Called when a TLS handshake initiated by start_tls() completes successfully.
    """
    None

  fun ref _on_tls_failure(reason: TLSFailureReason) =>
    """
    Called when a TLS handshake initiated by start_tls() fails.
    """
    None

  fun ref _on_idle_timeout() =>
    """
    Called when no successful send or receive has occurred for the configured duration.
    """
    None

  fun ref _on_idle_timer_failure() =>
    """
    Called when the idle timer's ASIO event subscription fails.
    """
    None

  fun ref _on_timer(token: TimerToken) =>
    """
    Called when a one-shot timer created by set_timer() fires.
    """
    None

  fun ref _on_timer_failure() =>
    """
    Called when the user timer's ASIO event subscription fails.
    """
    None

/// Union type for either lifecycle event receiver
type EitherLifecycleEventReceiver is
  (ServerLifecycleEventReceiver | ClientLifecycleEventReceiver)