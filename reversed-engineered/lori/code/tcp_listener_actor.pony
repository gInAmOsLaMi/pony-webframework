use "net"

/// TCPListenerActor trait
///
/// The actor trait a listener actor implements. Provide `_listener()` returning
/// the `TCPListener` the actor owns; the behaviors here deliver ASIO events to
/// it. Implement `_on_accept` to build a connection actor for each accepted
/// socket, and the listen lifecycle callbacks (`_on_listening`,
/// `_on_listen_failure`, `_on_closed`) as needed.
///
/// BUG PREVENTION: The listener actor is separate from the listener class,
/// allowing the application to structure its actors differently without changing
/// the accept loop logic. The listener class is a plain class, not an actor.
trait tag TCPListenerActor
  is AsioEventNotify
  
  fun ref _listener(): TCPListener

  fun ref _on_accept(fd: U32): TCPConnectionActor ?
    """
    Called when a connection is accepted.
    
    BUG PREVENTION: The application must return a connection actor. If it raises
    an error, the listener closes the fd directly (since no ASIO event has been
    created for it yet).
    """

  fun ref _on_closed() =>
    """
    Called after the listener is closed.
    """
    None

  fun ref _on_listen_failure() =>
    """
    Called if we are unable to open the listener.
    """
    None

  fun ref _on_listening() =>
    """
    Called once the listener is ready to accept connections.
    """
    None

  be dispose() =>
    """
    Stop listening.
    """
    _listener().close()

  be _event_notify(event: AsioEventID, flags: U32, arg: U32) =>
    """
    Handle ASIO event notification.
    
    BUG PREVENTION: `arg` is part of the runtime AsioEventNotify interface; the
    listener does not use it (it carried the IOCP accept fd under the old backend).
    """
    _listener()._event_notify(event, flags)

  be _connection_closed() =>
    """
    Called when a connection spawned by this listener has closed.
    
    BUG PREVENTION: This decrements the open connection count and resumes
    accepting if we were paused at the connection limit.
    """
    _listener()._connection_closed()

  be _finish_initialization() =>
    """
    Finish initialization after the constructor has run.
    """
    _listener()._finish_initialization()