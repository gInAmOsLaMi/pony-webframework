// protocol.pony — see types.pony for the package docstring.
// Distributed cycle detection protocol implementation.
// Implements the four-phase protocol:
// 1. Discovery (trace propagation)
// 2. Completeness verification
// 3. Quiescence confirmation (CONF/ACK, two rounds)
// 4. Destruction

use "collections"

// Callback interface for cycle detection notifications
interface CycleDetected
  fun ref apply(cycle: Cycle)

// Interface for sending protocol messages (demo wiring)
interface MessageSender
  fun ref send_trace(target: ActorId, chain: TraceChain)
  fun ref send_confirm_blocked(target: ActorId, candidate: Candidate)
  fun ref send_confirmed(target: ActorId, candidate: Candidate, responder: ActorId)
  fun ref send_denied(target: ActorId, candidate: Candidate, responder: ActorId)
  fun ref send_delegate(target: ActorId, candidate: Candidate)
  fun ref send_conf(target: ActorId, candidate: Candidate, round: U32)
  fun ref send_conf_ack(target: ActorId, candidate: Candidate, responder: ActorId, round: U32)
  fun ref send_conf_nack(target: ActorId, candidate: Candidate, responder: ActorId, round: U32)
  fun ref set_pending_destroy(act: ActorId)
  fun ref finalize(act: ActorId)
  fun ref send_release(act: ActorId, candidate: Candidate)
  fun ref destroy_actor(act: ActorId)

class DistCD
"""
The main protocol class that handles distributed cycle detection for one Pony actor.
"""
  var _state: DistCDState
  var _all_chains: Array[TraceChain] ref = Array[TraceChain]()  // For chain-content cleanup (demo)
  let _cycle_detected_callback: CycleDetected
  let _msg_sender: MessageSender
  let _env: Env

  new create(actor_id: ActorId, cycle_detected_callback: CycleDetected, msg_sender: MessageSender, env: Env) =>
    _state = DistCDState.create(actor_id, env)
    _cycle_detected_callback = cycle_detected_callback
    _msg_sender = msg_sender
    _env = env

  // ========== Public interface (called by demo) ==========

  fun ref acquire_reference(target: ActorId) =>
  """
  Called when this actor receives a new reference to another actor.
  """
    _state.add_outgoing(target)
    _state.increment_rc()
    // On-acquisition trigger: initiate trace immediately
    _initiate_trace_to(target)

  fun ref release_reference(target: ActorId) =>
  """
  Called when this actor drops a reference to another actor.
  """
    _state.remove_outgoing(target)
    _state.decrement_rc()
    // Connection lost triggers full epoch bump and cleanup
    _state.connection_lost(target, _all_chains)

  fun ref process_release(candidate: Candidate) =>
  """
  Called when this actor receives a RELEASE message during cycle destruction.
  """
    _state.process_release(candidate, _all_chains)

  fun ref on_block() =>
  """
  Called when the actor blocks (empty queue, rc > 0).
  """
    _state.set_queue_empty(true)
    _run_protocol_on_block()

  fun ref on_unblock() =>
  """
  Called when the actor unblocks (receives a message).
  """
    _state.set_queue_empty(false)

  fun ref has_pending_protocol_work(): Bool =>
  """
  Check if there's pending protocol work (for demo event loop)
  """
    (_state.leading_candidate() isnt None)
    or (_state.member_candidate() isnt None)
    or _state.destroy_ready()
    or _state.retrace_needed()

  fun ref self_id(): ActorId => _state.self_id()

  /// Debug: get protocol state as string
  fun ref debug_state_str(): String =>
  """
  Get actor ID (for debug)
  """
    "Actor " + _state.self_id().string() + ": leading=" + (_state.leading_candidate() isnt None).string() + " member=" + (_state.member_candidate() isnt None).string() + " destroy_ready=" + _state.destroy_ready().string() + " retrace=" + _state.retrace_needed().string() + " conf_state=" + _state.conf_state().string() + " confirmed_idle=" + _state.confirmed_idle().string() + " queue_empty=" + _state.queue_empty().string() + " rc=" + _state.rc().string() + " outgoing=" + _state.outgoing().size().string()

  fun ref debug_is_leader(): Bool => _state.is_leader()

  /// Handle incoming protocol messages (simulated for demo)
  fun ref handle_trace_route(chain: TraceChain) =>
  """
  Debug: check leader status
  """
    _state.set_queue_empty(false)
    _handle_trace_route(chain)
    _state.set_queue_empty(true)

  fun ref handle_confirm_blocked(candidate: Candidate) =>
    let queue_was_empty = _state.queue_empty()
    _state.set_queue_empty(false)
    _handle_confirm_blocked(candidate, queue_was_empty)
    _state.set_queue_empty(true)

  fun ref handle_confirmed(candidate: Candidate, responder: ActorId) =>
    _state.set_queue_empty(false)
    _handle_confirmed(candidate, responder)
    _state.set_queue_empty(true)

  fun ref handle_denied(candidate: Candidate, responder: ActorId) =>
    _state.set_queue_empty(false)
    _handle_denied(candidate, responder)
    _state.set_queue_empty(true)

  fun ref handle_delegate(candidate: Candidate) =>
    _state.set_queue_empty(false)
    _handle_delegate(candidate)
    _state.set_queue_empty(true)

  fun ref handle_release(candidate: Candidate) =>
    _state.set_queue_empty(false)
    _handle_release(candidate)
    _state.set_queue_empty(true)

  fun ref handle_conf_response(candidate: Candidate, ack: Bool, round: U32) =>
    _state.set_queue_empty(false)
    _handle_conf_response(candidate, ack, round)
    _state.set_queue_empty(true)

  fun ref handle_conf(candidate: Candidate, round: U32) =>
    let queue_was_empty = _state.queue_empty()
    _state.set_queue_empty(false)
    _handle_conf(candidate, round, queue_was_empty)
    _state.set_queue_empty(true)

  // ========== Phase 1: Discovery (Trace Propagation) ==========

  fun ref _initiate_trace_to(target: ActorId) =>
  """
  Initiate a trace to a specific target.
  """
    if _state.outgoing().contains(target) then
      let chain: TraceChain = TraceChain.create()
      chain.push(TraceEntry.create(_state.self_id(), _state.epoch()))
      _send_trace(target, chain)
    end

  fun ref _send_trace(target: ActorId, chain: TraceChain) =>
  """
  Send a trace message to a target actor (demo hook).
  """
    _msg_sender.send_trace(target, chain)

  fun ref _handle_trace_route(chain: TraceChain) =>
  """
  Handle incoming TRACE ROUTE message.
  """
    // Track this chain for chain-content cleanup
    _all_chains.push(chain.clone())

    // If actor has no outgoing connections, discard (can't be part of cycle)
    if _state.outgoing().size() == 0 then
      return
    end

    // Check if our actor ID is in the chain
    match chain.index_of(_state.self_id())
    | let idx: USize =>
      // Self appears in chain - cycle detected!
      try
        let entry = chain.entries()(idx)?
        if entry.epoch != _state.epoch() then
          // Stale trace - epoch mismatch
          return
        end

        // Extract cycle
        let cycle_chain = chain.subchain_from(idx)
        let cycle_members = cycle_chain.entries().clone()
        // Convert to sorted ActorId array
        let members_arr = Array[ActorId]()
        for e in cycle_members.values() do
          members_arr.push(e.act)
        end
        let cycle = Cycle.create(members_arr)

        // Add to known cycles (deduplicated)
        if _state.add_cycle(cycle) then
          _cycle_detected_callback.apply(cycle)
        end
      end

    else
      // Self not in chain - forward to one outgoing connection
      try
        let originator = chain.entries()(0)?.act
        let targets = _state.outgoing()
        if targets.size() > 0 then
          // Simple selection: hash originator to pick target
          let target_idx = (originator.hash() % targets.size()).usize()
          let target = targets(target_idx)?
          let augmented_chain = chain.clone()
          augmented_chain.push(TraceEntry.create(_state.self_id(), _state.epoch()))

          // Check dedup
          if not _state.trace_dedup().is_duplicate(target, augmented_chain) then
            _state.trace_dedup().record_sent(target, augmented_chain)
            _send_trace(target, augmented_chain)
          end
        end
      end
    end

  // ========== Phase 2: Completeness Verification ==========

  fun ref _run_protocol_on_block() =>
  """
  Run protocol logic when actor blocks.
  """
    // If destruction is ready, do it
    if _state.destroy_ready() then
      match _state.leading_candidate()
      | let candidate: Candidate =>
        _do_destruction(candidate)
        return
      end
    end

    // If retrace needed, initiate traces to all outgoing connections
    if _state.retrace_needed() then
      _state.set_retrace_needed(false)
      for target in _state.outgoing().values() do
        _initiate_trace_to(target)
      end
    end

    // If we have a member candidate and confirmed_idle, we don't re-run try_confirm
    if (_state.member_candidate() isnt None) and _state.confirmed_idle() then
      return
    end

    // If we're already leading a confirmation, don't start another
    if _state.leading_candidate() isnt None then
      return
    end

    // Try to confirm if we're the leader and conditions met
    _try_confirm()

  fun ref _try_confirm() =>
  """
  Try to initiate confirmation as leader.
  """
    let is_leader = _state.is_leader()
    _env.out.print("    _try_confirm: Actor " + _state.self_id().string() + " is_leader=" + is_leader.string() + " conf_state=" + _state.conf_state().string() + " queue_empty=" + _state.queue_empty().string() + " is_complete=" + _state.is_complete().string() + " member_candidate=" + (_state.member_candidate() isnt None).string())
    if not is_leader then return end
    if _state.conf_state() != ConfState.none() then return end

    // Leader must be blocked with empty queue and rc == appearance_count
    // Save queue state at start of confirmation
    let queue_was_empty = _state.queue_empty()
    if not queue_was_empty then return end
    if not _state.is_complete() then return end

    // Build candidate and send CONFIRM BLOCKED to all members
    let candidate = _state.build_candidate()
    _state.set_leading_candidate(candidate)
    _state.set_conf_state(ConfState.completeness_waiting())
    _state.init_pending_responses(candidate.members())
    // Store queue state for quiescence confirmation
    _state.set_saved_queue_empty(queue_was_empty)

    // Send to all members (including self for uniform processing)
    for member in candidate.members().values() do
      if member == _state.self_id() then
        // Self-check: we already verified completeness and queue empty
        // Call internal handler directly to avoid queue_empty flag manipulation
        _handle_confirmed(candidate, _state.self_id())
      else
        _send_confirm_blocked(member, candidate)
      end
    end

  fun ref _send_confirm_blocked(target: ActorId, candidate: Candidate) =>
  """
  Send CONFIRM BLOCKED to a member.
  """
    _msg_sender.send_confirm_blocked(target, candidate)

  fun ref _handle_confirm_blocked(candidate: Candidate, queue_was_empty: Bool) =>
  """
  Handle CONFIRM BLOCKED message (as member).
  """
    // Store candidate for response routing
    _state.set_member_candidate(candidate)

    // Check completeness and queue empty using candidate's records
    let my_appearances = candidate.appearance_count(_state.self_id())
    let complete = (_state.rc() == my_appearances)
    let queue_ok = queue_was_empty

    if complete and queue_ok then
      _send_confirmed(candidate, _state.self_id())
    else
      _send_denied(candidate, _state.self_id())
    end

  fun ref _send_confirmed(candidate: Candidate, responder: ActorId) =>
  """
  Send CONFIRMED response to leader.
  """
    _msg_sender.send_confirmed(candidate.leader(), candidate, responder)

  fun ref _send_denied(candidate: Candidate, responder: ActorId) =>
  """
  Send DENIED response to leader.
  """
    _msg_sender.send_denied(candidate.leader(), candidate, responder)

  fun ref _handle_confirmed(candidate: Candidate, responder: ActorId) =>
  """
  Handle CONFIRMED response (as leader).
  """
    match _state.leading_candidate()
    | let leading: Candidate =>
      if not leading.eq(candidate) then return end
      _state.record_confirmed()
      _check_all_responses(candidate)
    else
      return
    end

  fun ref _handle_denied(candidate: Candidate, responder: ActorId) =>
  """
  Handle DENIED response (as leader).
  """
    match _state.leading_candidate()
    | let leading: Candidate =>
      if not leading.eq(candidate) then return end
      _state.record_denied(responder)
      _check_all_responses(candidate)
    else
      return
    end

  fun ref _check_all_responses(candidate: Candidate) =>
  """
  Check if all members have responded.
  """
    if not _state.all_responded() then return end

    if _state.any_denied() then
      // Delegate to first denier
      match _state.first_denier()
      | let denier: ActorId =>
        _delegate_leadership(candidate, denier)
      end
    else
      // All confirmed - proceed to quiescence confirmation
      _state.set_conf_state(ConfState.conf_round1())
      _send_conf_round(candidate, 1)
    end

  fun ref _delegate_leadership(candidate: Candidate, denier: ActorId) =>
  """
  Delegate leadership to a denier.
  """
    // Create new candidate with denier as leader
    let new_candidate = Candidate.create(
      candidate.members(),
      candidate.cycles(),
      denier
    )
    _state.set_leading_candidate(None)
    _state.set_conf_state(ConfState.none())

    // Send DELEGATE to denier
    _msg_sender.send_delegate(denier, new_candidate)

  fun ref _handle_delegate(candidate: Candidate) =>
  """
  Handle DELEGATE message (become new leader).
  """
    _state.set_leading_candidate(candidate)
    _state.set_conf_state(ConfState.none())
    // Re-enter confirmation as new leader
    _try_confirm()

  // ========== Phase 3: Quiescence Confirmation (CONF/ACK, two rounds) ==========

  fun ref _start_quiescence_confirmation(candidate: Candidate) =>
  """
  After all members confirm completeness, proceed to quiescence confirmation.
  """
    _state.set_conf_state(ConfState.conf_round1())
    _send_conf_round(candidate, 1)

  fun ref _send_conf_round(candidate: Candidate, round: U32) =>
  """
  Send CONF (quiescence check) for a specific round.
  """
    _env.out.print("    _send_conf_round: Actor " + _state.self_id().string() + " round=" + round.string() + " queue_empty=" + _state.queue_empty().string())
    // Leader self-check before sending
    if not _state.queue_empty() then
      _env.out.print("    ABORT: leader queue not empty")
      _abort_confirmation(candidate)
      return
    end

    _state.init_conf_round(candidate.members(), round)

    for member in candidate.members().values() do
      if member == _state.self_id() then
        // Self-check: call internal handler directly to avoid queue_empty flag manipulation
        _handle_conf(candidate, round, true)
      else
        _send_conf(member, candidate, round)
      end
    end

  fun ref _send_conf(target: ActorId, candidate: Candidate, round: U32) =>
  """
  Send CONF message to a member.
  """
    _msg_sender.send_conf(target, candidate, round)

  fun ref _handle_conf(candidate: Candidate, round: U32, queue_was_empty: Bool) =>
  """
  Handle CONF message (as member).
  """
    let queue_ok = queue_was_empty

    if queue_ok then
      _send_conf_ack(candidate, _state.self_id(), round)
      if round == 2 then
        _state.set_confirmed_idle(true)
      end
    else
      _send_conf_nack(candidate, _state.self_id(), round)
    end

  fun ref _send_conf_ack(candidate: Candidate, responder: ActorId, round: U32) =>
  """
  Send CONF ACK to leader.
  """
    _msg_sender.send_conf_ack(candidate.leader(), candidate, responder, round)

  fun ref _send_conf_nack(candidate: Candidate, responder: ActorId, round: U32) =>
  """
  Send CONF NACK to leader.
  """
    _msg_sender.send_conf_nack(candidate.leader(), candidate, responder, round)

  fun ref _handle_conf_response(candidate: Candidate, ack: Bool, round: U32) =>
  """
  Handle CONF ACK/NACK responses (as leader).
  """
    _env.out.print("    _handle_conf_response: Actor " + _state.self_id().string() + " ack=" + ack.string() + " round=" + round.string() + " received=" + _state.conf_round_received().string() + "/" + _state.conf_round_pending().size().string() + " any_nack=" + _state.conf_round_any_nack().string())
    if ack then
      _state.record_conf_ack()
    else
      _state.record_conf_nack()
    end

    if not _state.conf_round_all_responded() then return end

    if _state.conf_round_any_nack() then
      _env.out.print("    ABORT: NACK received")
      _abort_confirmation(candidate)
    else
      if round == 1 then
        _state.set_conf_state(ConfState.conf_round2())
        _send_conf_round(candidate, 2)
      else
        // All round 2 ACKs received
        _state.set_destroy_ready(true)
        // Destruction happens on next on_block
      end
    end

  fun ref _abort_confirmation(candidate: Candidate) =>
  """
  Abort confirmation: clear state, remove cycles.
  """
    _env.out.print("    _abort_confirmation: Actor " + _state.self_id().string())
    _state.set_leading_candidate(None)
    _state.set_member_candidate(None)
    _state.set_conf_state(ConfState.none())
    _state.set_confirmed_idle(false)
    _state.set_destroy_ready(false)
    _state.clear_confirmation_state()
    _state.clear_conf_round_state()

    // Remove component's cycles from known_cycles
    for c in candidate.cycles().values() do
      var i: USize = 0
      while i < _state.known_cycles().size() do
        try
          if _state.known_cycles()(i)?.eq(c) then
            _state.known_cycles().remove(i, 1)
            break
          end
        end
        i = i + 1
      end
    end

  // ========== Phase 4: Destruction ==========

  fun ref _do_destruction(candidate: Candidate) =>
  """
  Called on block when destroy_ready is true.
  """
    // Pass 1: setpendingdestroy on all members
    for member in candidate.members().values() do
      _msg_sender.set_pending_destroy(member)
    end

    // Pass 2: finalizers on all members
    for member in candidate.members().values() do
      _msg_sender.finalize(member)
    end

    // Pass 3: sendrelease on all members
    for member in candidate.members().values() do
      _msg_sender.send_release(member, candidate)
    end

    // Pass 4: destroy non-leader members
    for member in candidate.members().values() do
      if member != _state.self_id() then
        _msg_sender.destroy_actor(member)
      end
    end

    // Leader self-destruct
    _state.actor_destroyed(_all_chains)
    _msg_sender.destroy_actor(_state.self_id())

  fun ref _handle_release(candidate: Candidate) =>
  """
  Handle RELEASE message (as member).
  """
    // Re-verify conditions at destruction time (model finding 3)
    if not _state.queue_empty() then return end
    if not _state.is_complete() then return end
    // Process release (drop connections, epoch bump, cleanup)
    _state.process_release(candidate, _all_chains)
    // After GC releases, if rc==0 and queue empty, self-reap
    if (_state.rc() == 0) and _state.queue_empty() then
      _state.actor_destroyed(_all_chains)
      _msg_sender.destroy_actor(_state.self_id())
    end
