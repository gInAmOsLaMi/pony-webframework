use "collections"
use "net"

/// TCP Listener
///
/// The TCP listener: opens a listening socket, runs the accept loop, and
/// enforces the connection limit. A TCPListenerActor owns one and delegates to
/// it.
///
/// BUG PREVENTION DESIGN:
///
/// 1. Connection Limit Enforcement
///    - Track open connections
///    - Pause accepting when limit reached
///    - Resume automatically when connections close
///    - Prevents resource exhaustion
///
/// 2. Straggler Cleanup
///    - Clean up failed connection attempts
///    - Prevents fd leaks and stale events
///
/// 3. Lifecycle Management
///    - Explicit listening state
///    - Proper cleanup on close
///    - Prevents resource leaks
class TCPListener
  var _tcp: TCPBackend = RuntimeBackend
  let _host: String
  let _port: String
  let _limit: (MaxSpawn | None)
  let _ip_version: IPVersion
  var _open_connections: U32 = 0
  var _paused: Bool = false
  var _event: AsioEventID = AsioEvent.none()
  var _fd: U32 = -1
  var _listening: Bool = false
  var _enclosing: (TCPListenerActor ref | None)

  new create(auth: TCPListenAuth,
    host: String,
    port: String,
    enclosing: TCPListenerActor ref,
    ip_version: IPVersion = DualStack,
    limit: (MaxSpawn | None) = DefaultMaxSpawn())
  =>
    """
    Create a TCP listener.
    
    BUG PREVENTION: The connection limit prevents resource exhaustion. The
    default limit is 100,000 connections. Pass None to disable the limit.
    """
    _host = host
    _port = port
    _ip_version = ip_version
    _limit = limit
    _enclosing = enclosing
    enclosing._finish_initialization()

  new none() =>
    """
    A placeholder listener for the actor's field before real initialization.
    """
    _host = ""
    _port = ""
    _limit = None
    _ip_version = DualStack
    _enclosing = None

  fun ref close() =>
    """
    Close the listener.
    
    BUG PREVENTION: Proper cleanup - unsubscribe event, close fd, notify actor.
    On POSIX, stdlib owns the close. On Windows, readiness backend owns it
    (closed when deferred REMOVE is seen).
    """
    match \exhaustive\ _enclosing
    | let e: TCPListenerActor ref =>
      if _listening then
        _listening = false
        
        if not _event.is_null() then
          PonyAsio.unsubscribe(_event)
          // POSIX closes the listener fd here. On Windows the readiness backend
          // owns the close: it happens when the deferred
          // ProcessSocketNotifications REMOVE from the unsubscribe above is
          // seen, so closing here would strand the disposal handshake. The
          // accepted/rejected fds in _accept are raw (never subscribed), so
          // those closes stay cross-platform.
          ifdef not windows then
            _tcp.close(_fd)
          end
          _fd = -1
          e._on_closed()
        end
      end
    | None =>
      _Unreachable()
    end

  fun ref local_address(): NetAddress =>
    """
    Return the local IP address. If this TCPListener is closed then the
    address returned is invalid.
    """
    let ip = recover NetAddress end
    _tcp.sockname(_fd, ip)
    ip

  fun ref _event_notify(event: AsioEventID, flags: U32) =>
    """
    Handle ASIO event notification.
    
    BUG PREVENTION: Check event identity to ensure we're handling the right event.
    Check errored before readable to prevent trying to accept on a broken socket.
    """
    if event isnt _event then
      return
    end

    if AsioEvent.errored(flags) then
      close()
      return
    end

    if AsioEvent.readable(flags) then
      _accept()
    end

    if AsioEvent.disposable(flags) then
      PonyAsio.destroy(_event)
      _event = AsioEvent.none()
      _listening = false
    end

  fun ref _accept() =>
    """
    Accept loop - accept connections until limit or no more ready.
    
    BUG PREVENTION: 
    1. Check connection limit before each accept
    2. Close fd if _on_accept raises error (raw fd, never subscribed)
    3. Pause when limit reached, resume when connections close
    
    This prevents:
    - Resource exhaustion from too many connections
    - fd leaks from rejected connections
    - Stale events from abandoned connections
    """
    match \exhaustive\ _enclosing
    | let e: TCPListenerActor ref =>
      if _listening then
        while not _at_connection_limit() do
          var fd = _tcp.accept(_event)

          // 0: would block, -1: error
          if fd <= 0 then
            return
          end

          try
            let opened = e._on_accept(fd.u32())?
            opened._register_spawner(e)
            _open_connections = _open_connections + 1
          else
            // Rejected before an event was created — raw fd, close on both
            // platforms.
            _tcp.close(fd.u32())
          end
        end

        _paused = true
      else
        // It's possible that after closing, we got an event for a connection
        // attempt. If the listener is not open, do not start a new connection.
        return
      end
    | None =>
      _Unreachable()
    end

  fun _at_connection_limit(): Bool =>
    """
    Check if we're at the connection limit.
    """
    match \exhaustive\ _limit
    | let l: MaxSpawn => _open_connections >= l()
    | None => false
    end

  fun ref _connection_closed() =>
    """
    Called when a connection spawned by this listener has closed.
    
    BUG PREVENTION: Decrement open connection count and resume accepting if
    we were paused at the connection limit.
    """
    _open_connections = _open_connections - 1
    if _paused and not _at_connection_limit() then
      _paused = false
      _accept()
    end

  fun ref _finish_initialization() =>
    """
    Finish initialization after the constructor has run.
    
    BUG PREVENTION: Create ASIO event and subscribe for accept-readiness.
    If listen fails, notify actor.
    """
    match \exhaustive\ _enclosing
    | let e: TCPListenerActor ref =>
      _event = _tcp.listen(e, _host, _port where ip_version = _ip_version)
      if not _event.is_null() then
        _fd = PonyAsio.event_fd(_event)
        _listening = true
        e._on_listening()
      else
        e._on_listen_failure()
      end
    | None =>
      _Unreachable()
    end

// MaxSpawn - validated maximum number of concurrent connections
primitive MaxSpawnValidator
  fun apply(value: U32): ValidationResult =>
    if value == 0 then
      recover val
        ValidationFailure("max spawn must be greater than zero")
      end
    else
      ValidationSuccess
    end

type MaxSpawn is Constrained[U32, MaxSpawnValidator]

type MakeMaxSpawn is MakeConstrained[U32, MaxSpawnValidator]

primitive DefaultMaxSpawn
  """
  Returns a MaxSpawn with the default connection limit of 100,000.
  """
  fun apply(): MaxSpawn =>
    match \exhaustive\ MakeMaxSpawn(100_000)
    | let m: MaxSpawn => m
    | let _: ValidationFailure =>
      // Known unreachable: 100,000 is always valid.
      _Unreachable()
      apply()
    end

// ConnectionTimeout - validated connection timeout duration
primitive ConnectionTimeoutValidator
  fun apply(value: U64): ValidationResult =>
    if value == 0 then
      recover val
        ValidationFailure("connection timeout must be greater than zero")
      end
    elseif value > _max_millis() then
      recover val
        ValidationFailure(
          "connection timeout must be at most " +
            _max_millis().string() +
            " milliseconds")
      end
    else
      ValidationSuccess
    end

  fun _max_millis(): U64 =>
    """
    The maximum connection timeout in milliseconds. Values above this would
    overflow U64 when converted to nanoseconds internally.
    """
    U64.max_value() / 1_000_000

type ConnectionTimeout is Constrained[U64, ConnectionTimeoutValidator]

type MakeConnectionTimeout is MakeConstrained[U64, ConnectionTimeoutValidator]

// IdleTimeout - validated idle timeout duration
primitive IdleTimeoutValidator
  fun apply(value: U64): ValidationResult =>
    if value == 0 then
      recover val
        ValidationFailure("idle timeout must be greater than zero")
      end
    elseif value > _max_millis() then
      recover val
        ValidationFailure(
          "idle timeout must be at most " +
            _max_millis().string() +
            " milliseconds")
      end
    else
      ValidationSuccess
    end

  fun _max_millis(): U64 =>
    """
    The maximum idle timeout in milliseconds. Values above this would
    overflow U64 when converted to nanoseconds internally.
    """
    U64.max_value() / 1_000_000

type IdleTimeout is Constrained[U64, IdleTimeoutValidator]

type MakeIdleTimeout is MakeConstrained[U64, IdleTimeoutValidator]

// TimerDuration - validated timer duration
primitive TimerDurationValidator
  fun apply(value: U64): ValidationResult =>
    if value == 0 then
      recover val
        ValidationFailure("timer duration must be greater than zero")
      end
    elseif value > _max_millis() then
      recover val
        ValidationFailure(
          "timer duration must be at most " +
            _max_millis().string() +
            " milliseconds")
      end
    else
      ValidationSuccess
    end

  fun _max_millis(): U64 =>
    """
    The maximum timer duration in milliseconds. Values above this would
    overflow U64 when converted to nanoseconds internally.
    """
    U64.max_value() / 1_000_000

type TimerDuration is Constrained[U64, TimerDurationValidator]

type MakeTimerDuration is MakeConstrained[U64, TimerDurationValidator]