use "net"
use @pony_os_accept[I32](event: AsioEventID)
use @pony_os_connect_tcp[U32](the_actor: AsioEventNotify, ip: String val, service: String val, hostname: String val) ?
use @pony_os_connect_tcp4[U32](the_actor: AsioEventNotify, ip: String val, service: String val, hostname: String val) ?
use @pony_os_connect_tcp6[U32](the_actor: AsioEventNotify, ip: String val, service: String val, hostname: String val) ?
use @pony_os_keepalive[None](fd: U32, secs: U32)
use @pony_os_listen_tcp[AsioEventID](the_actor: AsioEventNotify, ip: String val, service: String val)
use @pony_os_listen_tcp4[AsioEventID](the_actor: AsioEventNotify, ip: String val, service: String val)
use @pony_os_listen_tcp6[AsioEventID](the_actor: AsioEventNotify, ip: String val, service: String val)
use @pony_os_peername[Bool](fd: U32, ip: NetAddress tag)
use @pony_os_recv[U8](event: AsioEventID, data: Array[U8] iso, next_size: USize) ?
use @pony_os_sendv[U8](ev: AsioEventID, data: Array[Array[U8] box box]) ?
use @pony_os_socket_close[None](fd: U32)
use @pony_os_socket_shutdown[None](fd: U32)
use @pony_os_sockname[Bool](fd: U32, ip: NetAddress tag)
use @pony_os_writev_max[I32]()
// TCPBackend trait - the operations a connection and listener need from the runtime.
// RuntimeBackend is the production implementation; test code can substitute a fake
// to drive the connection state machine without real sockets.
//
// BUG PREVENTION: Separating backend from connection logic allows testing the state
// machine without real sockets, and isolates platform-specific FFI bugs from
// connection state corruption.
trait ref TCPBackend
  new create()
  fun ref listen(the_actor: AsioEventNotify,
    host: String,
    port: String,
    ip_version: IPVersion = DualStack)
    : AsioEventID
    """
    Open a listening socket bound to host:port and subscribe the_actor for
    accept-readiness events. Returns the ASIO event, or a null event on failure.
    """
  fun ref accept(event: AsioEventID): I32
    """
    Accept one pending connection on the listening socket behind event.
    Returns the fd (> 0), 0 if none is ready, or -1 on error.
    """
  fun ref close(fd: U32)
    """
    Close the socket.
    """
  fun ref connect(the_actor: AsioEventNotify,
    host: String,
    port: String,
    from: String,
    asio_flags: U32,
    ip_version: IPVersion = DualStack)
    : U32
    """
    Start non-blocking TCP connection attempts to host:port.
    Returns the number of attempts started (one per resolved address).
    Zero means every attempt failed immediately.
    """

  fun ref keepalive(fd: U32, secs: U32)
    """
    Enable TCP keepalive on fd with an interval of secs seconds.
    """

  fun ref peername(fd: U32, ip: NetAddress tag): Bool
    """
    Fill ip with the remote address of fd. Returns true on success.
    """

  fun ref receive(event: AsioEventID,
    buffer: Pointer[U8] tag,
    size: USize)
    : (SocketResult, USize)
    """
    Receive up to size bytes into buffer. The call is synchronous and
    non-blocking: SocketResultRetry means no data was available,
    SocketResultError means an unrecoverable error or peer close.
    """

  fun ref shutdown(fd: U32)
    """
    Shut down the write side of fd.
    """

  fun ref sockname(fd: U32, ip: NetAddress tag): Bool
    """
    Fill ip with the local address of fd. Returns true on success.
    """

  fun ref sendv(event: AsioEventID,
    data: Array[ByteSeq] box,
    from: USize,
    count: USize,
    first_buffer_byte_offset: USize = 0)
    : (SocketResult, USize) ?
    """
    Send count buffers from data starting at index from.
    Returns the tri-state socket result plus the number of bytes
    sent on SocketResultOk. The call is synchronous and non-blocking.
    """

  fun ref writev_max(): I32
    """
    Maximum number of buffers a single sendv call may carry.
    """

// RuntimeBackend - wraps the runtime's pony_os_* TCP functions
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    buffer: Pointer[U8] tag,
    size: USize,
    count_out: Pointer[USize])
    iov: Pointer[(Pointer[U8] tag, USize)] tag,
    iovcnt: I32,
    count_out: Pointer[USize])

class RuntimeBackend is TCPBackend
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag,
    from: Pointer[U8] tag,
    asio_flags: U32)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    host: Pointer[U8] tag,
    port: Pointer[U8] tag)
    buffer: Pointer[U8] tag,
    size: USize,
    count_out: Pointer[USize])
    iov: Pointer[(Pointer[U8] tag, USize)] tag,
    iovcnt: I32,
    count_out: Pointer[USize])


  new create() => None

  fun ref listen(the_actor: AsioEventNotify,
    host: String,
    port: String,
    ip_version: IPVersion = DualStack)
    : AsioEventID
  =>
    match \exhaustive\ ip_version
    | IP4 =>
      @pony_os_listen_tcp4(the_actor, host.cstring(), port.cstring())
    | IP6 =>
      @pony_os_listen_tcp6(the_actor, host.cstring(), port.cstring())
    | DualStack =>
      @pony_os_listen_tcp(the_actor, host.cstring(), port.cstring())
    end

  fun ref accept(event: AsioEventID): I32 =>
    @pony_os_accept(event)

  fun ref close(fd: U32) =>
    @pony_os_socket_close(fd)

  fun ref connect(the_actor: AsioEventNotify,
    host: String,
    port: String,
    from: String,
    asio_flags: U32,
    ip_version: IPVersion = DualStack)
    : U32
  =>
    match \exhaustive\ ip_version
    | IP4 =>
      @pony_os_connect_tcp4(
        the_actor,
        host.cstring(),
        port.cstring(),
        from.cstring(),
        asio_flags)
    | IP6 =>
      @pony_os_connect_tcp6(
        the_actor,
        host.cstring(),
        port.cstring(),
        from.cstring(),
        asio_flags)
    | DualStack =>
      @pony_os_connect_tcp(
        the_actor,
        host.cstring(),
        port.cstring(),
        from.cstring(),
        asio_flags)
    end

  fun ref keepalive(fd: U32, secs: U32) =>
    @pony_os_keepalive(fd, secs)

  fun ref peername(fd: U32, ip: NetAddress tag): Bool =>
    @pony_os_peername(fd, ip)

  fun ref receive(event: AsioEventID,
    buffer: Pointer[U8] tag,
    size: USize)
    : (SocketResult, USize)
  =>
    var count: USize = 0
    let result =
      SocketResultDecoder(@pony_os_recv(event, buffer, size, addressof count))
    (result, count)

  fun ref shutdown(fd: U32) =>
    @pony_os_socket_shutdown(fd)

  fun ref sockname(fd: U32, ip: NetAddress tag): Bool =>
    @pony_os_sockname(fd, ip)

  fun ref sendv(event: AsioEventID,
    data: Array[ByteSeq] box,
    from: USize,
    count: USize,
    first_buffer_byte_offset: USize = 0)
    : (SocketResult, USize) ?
  =>
    var bytes_sent: USize = 0
    let iov = Array[(Pointer[U8] tag, USize)](count)
    var i = from
    while i < (from + count) do
      let entry = data(i)?
      if (i == from) and (first_buffer_byte_offset > 0) then
        iov.push((entry.cpointer(first_buffer_byte_offset),
          entry.size() - first_buffer_byte_offset))
      else
        iov.push((entry.cpointer(), entry.size()))
      end
      i = i + 1
    end
    let result =
      SocketResultDecoder(
        @pony_os_sendv(
          event, iov.cpointer(), count.i32(), addressof bytes_sent))
    (result, bytes_sent)

  fun ref writev_max(): I32 =>
    @pony_os_writev_max()

// SocketResultDecoder - decodes the U8 returned by pony_os_* socket functions
// into a SocketResult union. This is the Pony-side dual of pony_socket_result_t
// defined in src/libponyrt/lang/socket.h of ponyc.
primitive SocketResultDecoder
  fun apply(v: U8): SocketResult =>
    match v
    | SocketResultOk() => SocketResultOk
    | SocketResultRetry() => SocketResultRetry
    else SocketResultError
    end
