use "net"

/// TCPConnectionActor trait
///
/// The actor trait a connection actor implements. Provide `_connection()`
/// returning the `_TCPConnection` the actor owns; the behaviors here deliver
/// ASIO events, resumed reads, and failed-send notifications to it.
///
/// Implement this together with a `ClientLifecycleEventReceiver` or
/// `ServerLifecycleEventReceiver` for the connection callbacks.
///
/// BUG PREVENTION: Separating the actor trait from the connection class allows
/// the application to structure its actors differently without changing the
/// I/O logic. The connection class is a plain class, not an actor, so it can
/// be tested without actor scheduling concerns.
trait tag TCPConnectionActor
  is AsioEventNotify
  
  fun ref _connection(): _TCPConnection

  be dispose() =>
    """
    Close connection.
    
    BUG PREVENTION: hard_close() — disposal is unconditional teardown, not
    graceful shutdown. This prevents edge-triggered race conditions that make
    close() unreliable here.
    """
    _connection().hard_close()

  be _event_notify(event: AsioEventID, flags: U32, arg: U32) =>
    """
    Handle ASIO event notification.
    
    BUG PREVENTION: `arg` carried the IOCP completion byte count under the old
    Windows backend. With readiness notifications it is unused on every platform.
    """
    _connection()._event_notify(event, flags)

  be _read_again() =>
    """
    Resume reading: re-enter the read loop, which processes any buffered data
    and then reads from the socket. Same on every platform.
    """
    _connection().read_again()

  be _register_spawner(listener: TCPListenerActor) =>
    """
    Register the listener as the spawner of this connection.
    """
    _connection()._register_spawner(listener)

  be _notify_send_failed(token: SendToken) =>
    """
    Deferred delivery of _on_send_failed to the lifecycle event receiver.
    """
    _connection()._fire_on_send_failed(token)

  be _finish_initialization() =>
    """
    Finish initialization after the constructor has run.
    
    BUG PREVENTION: This is a self→self behavior queued during the constructor.
    dispose() comes from an external actor. Different senders have no ordering
    guarantee, so dispose() can race ahead. The _finish_initialization method
    checks for that and skips initialization if the connection is already closed.
    """
    _connection()._finish_initialization()