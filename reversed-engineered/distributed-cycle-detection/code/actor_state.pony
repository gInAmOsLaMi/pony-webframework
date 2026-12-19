// actor_state.pony — see types.pony for the package docstring.
// Per-actor distributed cycle detection state.

use "collections"

primitive ConfState
"""
Confirmation state for an actor
"""
  fun none(): U8 => 0
  fun completeness_waiting(): U8 => 1
  fun conf_round1(): U8 => 2
  fun conf_round2(): U8 => 3

class DistCDState
"""
Per-actor distributed cycle detection state
"""
  // Core protocol state
  var _epoch: Epoch = 0
  var _known_cycles: Array[Cycle] ref = Array[Cycle]()
  var _trace_dedup: TraceDedup = TraceDedup.create()
  var _retrace_needed: Bool = true  // Start true for initial trace

  // Confirmation state (only non-null when actively confirming)
  var _leading_candidate: (Candidate | None) = None
  var _member_candidate: (Candidate | None) = None
  var _conf_state: U8 = ConfState.none()
  var _confirmed_idle: Bool = false
  var _destroy_ready: Bool = false

  // Confirmation response tracking (for leader)
  var _pending_responses: Array[ActorId] ref = Array[ActorId]()
  var _responses_received: USize = 0
  var _any_denied: Bool = false
  var _first_denier: (ActorId | None) = None

  // Quiescence confirmation response tracking
  var _conf_round_pending: Array[ActorId] ref = Array[ActorId]()
  var _conf_round_received: USize = 0
  var _conf_round_any_nack: Bool = false
  var _conf_current_round: U32 = 0

  // Saved queue state for leader quiescence checks
  var _saved_queue_empty: Bool = true

  // For demo: track outgoing connections (references to other actors)
  var _outgoing: Array[ActorId] ref = Array[ActorId]()

  // For demo: track reference count (simulates ORCA rc)
  var _rc: USize = 0

  // For demo: message queue empty flag
  var _queue_empty: Bool = true

  // For demo: actor's own ID
  let _self_id: ActorId

  // For debug
  let _env: Env

  new create(self_id': ActorId, env: Env) =>
    _self_id = self_id'
    _retrace_needed = true
    _env = env

  // ========== Accessors ==========

  fun ref epoch(): Epoch => _epoch
  fun ref known_cycles(): Array[Cycle] ref => _known_cycles
  fun ref trace_dedup(): TraceDedup => _trace_dedup
  fun ref retrace_needed(): Bool => _retrace_needed
  fun ref leading_candidate(): (Candidate | None) => _leading_candidate
  fun ref member_candidate(): (Candidate | None) => _member_candidate
  fun ref conf_state(): U8 => _conf_state
  fun ref confirmed_idle(): Bool => _confirmed_idle
  fun ref destroy_ready(): Bool => _destroy_ready
  fun ref outgoing(): Array[ActorId] ref => _outgoing
  fun ref rc(): USize => _rc
  fun ref queue_empty(): Bool => _queue_empty
  fun ref self_id(): ActorId => _self_id

  // Confirmation response tracking accessors
  fun ref pending_responses(): Array[ActorId] ref => _pending_responses
  fun ref responses_received(): USize => _responses_received
  fun ref any_denied(): Bool => _any_denied
  fun ref first_denier(): (ActorId | None) => _first_denier

  // Quiescence confirmation response tracking accessors
  fun ref conf_round_pending(): Array[ActorId] ref => _conf_round_pending
  fun ref conf_round_received(): USize => _conf_round_received

  // Saved queue state accessor
  fun ref saved_queue_empty(): Bool => _saved_queue_empty

  // ========== Mutators ==========

  fun ref set_epoch(e: Epoch) => _epoch = e
  fun ref increment_epoch() => _epoch = _epoch + 1
  fun ref set_retrace_needed(v: Bool) => _retrace_needed = v
  fun ref set_leading_candidate(c: (Candidate | None)) =>
    _env.out.print("    set_leading_candidate: Actor " + _self_id.string() + " " + (if c is None then "None" else "Some" end))
    _leading_candidate = c
  fun ref set_member_candidate(c: (Candidate | None)) => _member_candidate = c
  fun ref set_conf_state(s: U8) => _conf_state = s
  fun ref set_confirmed_idle(v: Bool) => _confirmed_idle = v
  fun ref set_destroy_ready(v: Bool) => _destroy_ready = v
  fun ref set_saved_queue_empty(v: Bool) => _saved_queue_empty = v

  // Confirmation response tracking mutators
  fun ref init_pending_responses(members: Array[ActorId] ref) =>
    _pending_responses.clear()
    for m in members.values() do
      _pending_responses.push(m)
    end
    _responses_received = 0
    _any_denied = false
    _first_denier = None

  fun ref record_confirmed() =>
    _responses_received = _responses_received + 1

  fun ref record_denied(denier: ActorId) =>
    _responses_received = _responses_received + 1
    _any_denied = true
    if _first_denier is None then
      _first_denier = denier
    end

  fun ref all_responded(): Bool =>
    _responses_received == _pending_responses.size()

  fun ref clear_confirmation_state() =>
    _pending_responses.clear()
    _responses_received = 0
    _any_denied = false
    _first_denier = None

  // Quiescence confirmation response tracking
  fun ref init_conf_round(members: Array[ActorId] ref, round: U32) =>
    _conf_round_pending.clear()
    for m in members.values() do
      _conf_round_pending.push(m)
    end
    _conf_round_received = 0
    _conf_round_any_nack = false
    _conf_current_round = round

  fun ref record_conf_ack() =>
    _conf_round_received = _conf_round_received + 1

  fun ref record_conf_nack() =>
    _conf_round_received = _conf_round_received + 1
    _conf_round_any_nack = true

  fun ref conf_round_all_responded(): Bool =>
    _conf_round_received == _conf_round_pending.size()

  fun ref conf_round_any_nack(): Bool => _conf_round_any_nack

  fun ref conf_current_round(): U32 => _conf_current_round

  fun ref clear_conf_round_state() =>
    _conf_round_pending.clear()
    _conf_round_received = 0
    _conf_round_any_nack = false
    _conf_current_round = 0

  // ========== Connection management (demo) ==========

  fun ref add_outgoing(target: ActorId) =>
    if not _outgoing.contains(target) then
      _outgoing.push(target)
    end

  fun ref remove_outgoing(target: ActorId) =>
    var i: USize = 0
    while i < _outgoing.size() do
      try
        if _outgoing(i)? == target then
          _outgoing.remove(i, 1)
          return
        end
      end
      i = i + 1
    end

  fun ref increment_rc() => _rc = _rc + 1
  fun ref decrement_rc() => _rc = _rc - 1
  fun ref set_queue_empty(v: Bool) => _queue_empty = v

  // ========== Epoch bump and connection loss ==========

  fun ref full_epoch_bump(dropped_target: (ActorId | None)) =>
  """
  Full epoch bump: increment epoch, set retrace_needed, clear ALL known_cycles.
  """
    _epoch = _epoch + 1
    _retrace_needed = true
    _known_cycles.clear()
    match dropped_target
    | let dt: ActorId =>
      _trace_dedup.clear_target(dt)
    end
    _trace_dedup.clear_all()  // Full bump clears all dedup (conservative)

  fun ref light_epoch_bump() =>
  """
  Light epoch bump: increment epoch, set retrace_needed, KEEP known_cycles.
  """
    _epoch = _epoch + 1
    _retrace_needed = true
    // Keep known_cycles and trace_dedup intact

  fun ref connection_lost(target: ActorId, all_chains: Array[TraceChain] ref) =>
  """
  Connection lost: called when we lose a reference to `target`.
  """
    remove_outgoing(target)
    full_epoch_bump(target)
    // Remove cycles involving the dropped target
    var i: USize = 0
    while i < _known_cycles.size() do
      try
        if _known_cycles(i)?.contains(target) then
          _known_cycles.remove(i, 1)
        else
          i = i + 1
        end
      end
    end
    // Chain-content cleanup
    _trace_dedup.clear_mentioning(target, all_chains)

  fun ref process_release(candidate: Candidate, all_chains: Array[TraceChain] ref) =>
  """
  Process RELEASE message during cycle destruction.
  """
    let others = candidate.members()
    var i: USize = 0
    while i < others.size() do
      try
        let member = others(i)?
        if member != _self_id then
          remove_outgoing(member)
        end
      end
      i = i + 1
    end
    // Full epoch bump (destruction is a topology change)
    _epoch = _epoch + 1
    _retrace_needed = true
    // Remove all cycles involving any dropped member
    var cycles_to_remove: Array[Cycle] ref = Array[Cycle]()
    for c in _known_cycles.values() do
      for m in others.values() do
        if c.contains(m) then
          cycles_to_remove.push(c)
          break
        end
      end
    end
    for c in cycles_to_remove.values() do
      var j: USize = 0
      while j < _known_cycles.size() do
        try
          if _known_cycles(j)?.eq(c) then
            _known_cycles.remove(j, 1)
            break
          end
        end
        j = j + 1
      end
    end
    // Chain-content cleanup for all dropped members
    for m in others.values() do
      if m != _self_id then
        _trace_dedup.clear_mentioning(m, all_chains)
      end
    end

  fun ref actor_destroyed(all_chains: Array[TraceChain] ref) =>
  """
  Actor destruction: clear all state mentioning this actor.
  """
    _known_cycles.clear()
    _trace_dedup.clear_all_mentioning(_self_id, all_chains)
    _leading_candidate = None
    _member_candidate = None
    _conf_state = ConfState.none()
    _confirmed_idle = false
    _destroy_ready = false

  // ========== Cycle management ==========

  fun ref add_cycle(cycle: Cycle): Bool =>
  """
  Add a newly detected cycle to known_cycles.
  """
    // Check if already known (equal or superset exists)
    for existing in _known_cycles.values() do
      if existing.eq(cycle) or cycle.is_subset_of(existing) then
        return false  // Already known or subset of known
      end
    end
    // Remove any existing cycles that are subsets of the new one
    var i: USize = 0
    while i < _known_cycles.size() do
      try
        if existing_is_subset(_known_cycles(i)?, cycle) then
          _known_cycles.remove(i, 1)
        else
          i = i + 1
        end
      end
    end
    _known_cycles.push(cycle)
    true

  fun ref existing_is_subset(existing: Cycle, new_cycle: Cycle): Bool =>
    existing.is_subset_of(new_cycle)

  fun ref compute_component(): (Array[ActorId] ref, Array[Cycle] ref) =>
  """
  Compute the connected component from overlapping cycles.
  """
    if _known_cycles.size() == 0 then
      return (Array[ActorId](), Array[Cycle]())
    end

    // Start with first cycle as seed
    var component_members = Array[ActorId]()
    var component_cycles = Array[Cycle]()
    try
      let seed = _known_cycles(0)?
      for m in seed.members().values() do
        component_members.push(m)
      end
      component_cycles.push(seed)

      // Expand by finding overlapping cycles
      var changed = true
      while changed do
        changed = false
        for c in _known_cycles.values() do
          // Check if c overlaps with current component
          var overlaps = false
          for m in c.members().values() do
            if component_members.contains(m) then
              overlaps = true
              break
            end
          end
          if overlaps then
            // Add c's members to component
            for m in c.members().values() do
              if not component_members.contains(m) then
                component_members.push(m)
                changed = true
              end
            end
            // Add c to component cycles if not already there
            var found = false
            for ec in component_cycles.values() do
              if ec.eq(c) then found = true; break end
            end
            if not found then
              component_cycles.push(c)
              changed = true
            end
          end
        end
      end
    end

    // Deterministic leader tiebreak needs sorted members; insertion sort
    // keeps this dependency-free of stdlib sorting helpers.
    var i: USize = 1
    while i < component_members.size() do
      try
        let key = component_members(i)?
        var j = i
        while (j > 0) and (component_members(j - 1)? > key) do
          component_members.update(j, component_members(j - 1)?)?
          j = j - 1
        end
        component_members.update(j, key)?
      end
      i = i + 1
    end
    (component_members, component_cycles)

  fun ref component_leader(members: Array[ActorId] ref, cycles: Array[Cycle] ref): ActorId =>
  """
  Determine the leader of a component.
  Leader = actor with most appearances across component's cycles.
  Tiebreaker = lowest actor ID.
  """
    var best_actor: ActorId = 0
    var best_count: USize = 0
    var first = true

    for m in members.values() do
      var count: USize = 0
      for c in cycles.values() do
        if c.contains(m) then count = count + 1 end
      end
      if (first or (count > best_count)) or ((count == best_count) and (m < best_actor)) then
        best_actor = m
        best_count = count
        first = false
      end
    end
    best_actor

  fun ref is_leader(): Bool =>
  """
  Check if this actor is the leader of its component.
  """
    let comp = compute_component()
    let members = comp._1
    let cycles = comp._2
    if members.size() == 0 then return false end
    let leader = component_leader(members, cycles)
    leader == _self_id

  fun ref my_appearance_count(): USize =>
  """
  Get this actor's appearance count in the component.
  """
    let comp = compute_component()
    let cycles = comp._2
    var count: USize = 0
    for c in cycles.values() do
      if c.contains(_self_id) then count = count + 1 end
    end
    count

  fun ref is_complete(): Bool =>
  """
  Check completeness: rc == appearance_count?
  """
    _rc == my_appearance_count()

  fun ref build_candidate(): Candidate =>
  """
  Build a candidate record for the current component.
  """
    let comp = compute_component()
    let members = comp._1
    let cycles = comp._2
    let leader = component_leader(members, cycles)
    Candidate.create(members, cycles, leader)
