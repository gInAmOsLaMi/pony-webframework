// messages.pony — see types.pony for the package docstring.
// Protocol message types for distributed cycle detection.

use "collections"

// Base trait for all distributed cycle detection messages.
interface DistMessage
  fun ref msg_type(): U8

primitive MsgType
"""
Message type tags
"""
  fun trace_route(): U8 => 1
  fun confirm_blocked(): U8 => 2
  fun confirmed(): U8 => 3
  fun denied(): U8 => 4
  fun delegate(): U8 => 5
  fun release(): U8 => 6

class TraceRouteMessage is DistMessage
"""
TRACE ROUTE message: carries a trace chain for cycle discovery
"""
  var _chain: TraceChain

  new create(chain': TraceChain) => _chain = chain'

  fun ref chain(): TraceChain => _chain

  fun ref msg_type(): U8 => MsgType.trace_route()

class ConfirmBlockedMessage is DistMessage
"""
CONFIRM BLOCKED message: leader asks members to confirm quiescence
"""
  var _candidate: Candidate

  new create(candidate': Candidate) => _candidate = candidate'

  fun ref candidate(): Candidate => _candidate

  fun ref msg_type(): U8 => MsgType.confirm_blocked()

class ConfirmedMessage is DistMessage
"""
CONFIRMED response: member confirms it's blocked and complete
"""
  var _candidate: Candidate
  var _responder: ActorId

  new create(candidate': Candidate, responder': ActorId) =>
    _candidate = candidate'
    _responder = responder'

  fun ref candidate(): Candidate => _candidate
  fun ref responder(): ActorId => _responder

  fun ref msg_type(): U8 => MsgType.confirmed()

class DeniedMessage is DistMessage
"""
DENIED response: member denies (has external refs or non-empty queue)
"""
  var _candidate: Candidate
  var _responder: ActorId

  new create(candidate': Candidate, responder': ActorId) =>
    _candidate = candidate'
    _responder = responder'

  fun ref candidate(): Candidate => _candidate
  fun ref responder(): ActorId => _responder

  fun ref msg_type(): U8 => MsgType.denied()

class DelegateMessage is DistMessage
"""
DELEGATE message: leader delegates leadership to a denier
"""
  var _candidate: Candidate  // Updated with new leader

  new create(candidate': Candidate) => _candidate = candidate'

  fun ref candidate(): Candidate => _candidate

  fun ref msg_type(): U8 => MsgType.delegate()

class ReleaseMessage is DistMessage
"""
RELEASE message: leader initiates destruction of confirmed cycle
"""
  var _candidate: Candidate

  new create(candidate': Candidate) => _candidate = candidate'

  fun ref candidate(): Candidate => _candidate

  fun ref msg_type(): U8 => MsgType.release()
