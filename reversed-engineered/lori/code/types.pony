use "collections"

// Auth types - capability hierarchy for network operations
primitive NetAuth
  new create(from: AmbientAuth) => None

primitive TCPAuth
  new create(from: (AmbientAuth | NetAuth)) => None

primitive TCPListenAuth
  new create(from: (AmbientAuth | NetAuth | TCPAuth)) => None

primitive TCPConnectAuth
  new create(from: (AmbientAuth | NetAuth | TCPAuth)) => None

primitive TCPServerAuth
  new create(from: (AmbientAuth | NetAuth | TCPAuth | TCPListenAuth)) => None

primitive DNSAuth
  new create(from: (AmbientAuth | NetAuth)) => None

// IP version selection
primitive IP4
primitive IP6
primitive DualStack

type IPVersion is (IP4 | IP6 | DualStack)

// Socket operation results
primitive SocketResultOk
primitive SocketResultRetry
primitive SocketResultError

type SocketResult is (SocketResultOk | SocketResultRetry | SocketResultError)

// Read actions - what the read loop should do after _on_received
primitive KeepReading
primitive YieldReading

type ReadAction is (KeepReading | YieldReading)

// Send token - identifies a single send operation
class val SendToken is Equatable[SendToken]
  let id: USize

  new val _create(id': USize) => id = id'

  fun eq(that: box->SendToken): Bool => id == that.id
  fun ne(that: box->SendToken): Bool => not eq(that)

// Send results
primitive SendAccepted
primitive SendErrorNotConnected
primitive SendErrorNotWriteable

type SendError is (SendErrorNotConnected | SendErrorNotWriteable)
type SendResult is (SendAccepted | SendError)

// SSL receive results
primitive SSLAccepted
primitive SSLAuthFail
primitive SSLReady
primitive SSLClosed
primitive SSLError
primitive InvalidOperation

type SSLReceiveResult is
  (SSLAccepted | SSLReady | SSLAuthFail | SSLError | InvalidOperation)

type SSLReadResult is
  (Array[U8] iso^ | None | SSLClosed | SSLError | InvalidOperation)

// Connection failure reasons
primitive ConnectionFailedDNS
primitive ConnectionFailedTCP
primitive ConnectionFailedSSL
primitive ConnectionFailedTimeout
primitive ConnectionFailedTimerError

type ConnectionFailureReason is
  ( ConnectionFailedDNS
  | ConnectionFailedTCP
  | ConnectionFailedSSL
  | ConnectionFailedTimeout
  | ConnectionFailedTimerError )

// Start failure reasons
primitive StartFailedSSL
type StartFailureReason is StartFailedSSL

// TLS failure reasons
primitive TLSAuthFailed
primitive TLSGeneralError
type TLSFailureReason is (TLSAuthFailed | TLSGeneralError)

// Start TLS errors
primitive StartTLSNotConnected
primitive StartTLSAlreadyTLS
primitive StartTLSNotReady
primitive StartTLSSessionFailed

type StartTLSError is
  ( StartTLSNotConnected
  | StartTLSAlreadyTLS
  | StartTLSNotReady
  | StartTLSSessionFailed )

// Timer token
class val TimerToken is Equatable[TimerToken]
  let id: USize

  new val _create(id': USize) => id = id'

  fun eq(that: box->TimerToken): Bool => id == that.id
  fun ne(that: box->TimerToken): Bool => not eq(that)

// Set timer errors
primitive SetTimerNotOpen
primitive SetTimerAlreadyActive
type SetTimerError is (SetTimerNotOpen | SetTimerAlreadyActive)

// Hard close causes - why a hard close routes to a specific failure callback
primitive _ConnectTimedOut
primitive _ConnectTimerFailed
primitive _TLSAuthFailure
primitive _UnspecifiedCause

type _HardCloseCause is
  ( _ConnectTimedOut
  | _ConnectTimerFailed
  | _TLSAuthFailure
  | _UnspecifiedCause )

// TLS state - whether a connection is using TLS and whether session is usable
primitive _NoTLS

class _TLS
  let session: SSL

  new create(session': SSL) => session = consume session'

primitive _TLSDisposed

primitive _TLSFailed

type _TLSState is (_NoTLS | _TLS | _TLSDisposed | _TLSFailed)

// Read buffer management
primitive ReadBufferResized
primitive ReadBufferResizeBelowBufferSize
primitive ReadBufferResizeBelowUsed

type ReadBufferResizeResult is
  ( ReadBufferResized
  | ReadBufferResizeBelowBufferSize
  | ReadBufferResizeBelowUsed )

primitive BufferUntilSet
primitive BufferSizeAboveMinimum

type BufferUntilResult is (BufferUntilSet | BufferSizeAboveMinimum)

primitive Streaming

type BufferSize is USize

// Unreachable marker - for branches the compiler can't prove impossible
primitive _Unreachable
  fun apply(loc: SourceLoc = __loc) =>
    @fprintf(
      @pony_os_stderr(),
      ("Unreachable code reached at %s:%s\n" +
        "Please report this as a bug.\n")
        .cstring(),
      loc.file().cstring(),
      loc.line().string().cstring())
    @exit(1)

use @fprintf[I32](stream: Pointer[None] tag, fmt: Pointer[U8] tag, ...)
use @pony_os_stderr[Pointer[None]]()
use @exit[None](status: I32)

// NetAddress - simplified version for this implementation
class val NetAddress is Equatable[NetAddress]
  let _family: U16 = 0
  let _port: U16 = 0
  let _addr: U32 = 0
  let _addr1: U32 = 0
  let _addr2: U32 = 0
  let _addr3: U32 = 0
  let _addr4: U32 = 0
  let _scope: U32 = 0

  fun eq(that: box->NetAddress): Bool =>
    (_family == that._family) and
    (_port == that._port) and
    (_addr == that._addr) and
    (_addr1 == that._addr1) and
    (_addr2 == that._addr2) and
    (_addr3 == that._addr3) and
    (_addr4 == that._addr4) and
    (_scope == that._scope)

  fun ne(that: box->NetAddress): Bool => not eq(that)