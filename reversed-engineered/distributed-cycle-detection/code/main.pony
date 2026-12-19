// main.pony — see types.pony for the package docstring.
// Demo program: exercises the distributed cycle detection protocol on a ring cycle.

use "collections"

actor Main is MessageSender
"""
Main demo actor that orchestrates the test
"""
  let _env: Env
  var _actors: Map[ActorId, DistCD] ref = Map[ActorId, DistCD]()
  var _cycle_detected: Bool = false
  var _cycle_destroyed: Bool = false
  var _pending_traces: Array[(ActorId, TraceChain)] ref = Array[(ActorId, TraceChain)]()
  var _rounds: USize = 0

  new create(env: Env) =>
    _env = env
    _run_test()

  be _run_test() =>
    _env.out.print("=== Distributed Cycle Detection Demo ===")
    _env.out.print("")

    // Create 3 actors in a ring: A(0) -> B(1) -> C(2) -> A(0)
    let a = _create_actor(0)
    let b = _create_actor(1)
    let c = _create_actor(2)

    // Build ring: A references B, B references C, C references A
    _env.out.print("Building ring: A -> B -> C -> A")
    a.acquire_reference(1)  // A -> B
    b.acquire_reference(2)  // B -> C
    c.acquire_reference(0)  // C -> A

    _env.out.print("All references acquired. RC: A=1, B=1, C=1 (plus Main's refs)")
    _env.out.print("")

    // Drop Main's references so actors can block and self-reap if not in cycle
    _env.out.print("Dropping Main's references...")
    _drop_main_refs()

    // Let actors block (empty queue, rc > 0)
    _env.out.print("Actors blocking...")
    a.on_block()
    b.on_block()
    c.on_block()

    // Process all pending messages until quiescence
    _process_until_quiescent()

    // Verify results
    _verify_results()

  fun ref _create_actor(id: ActorId): DistCD =>
  """
  Create a DistCD with demo wiring
  """
    let act = DistCD.create(id, _CycleCallback(this), this, _env)
    _actors(id) = act
    act

  fun ref _on_cycle_detected(cycle: Cycle) =>
  """
  Callback when a cycle is detected
  """
    _env.out.print("  [CYCLE DETECTED] Members: " + _cycle_str(cycle))
    _cycle_detected = true

  fun ref _drop_main_refs() =>
  """
  Drop Main's references to the actors
  """
    None

  fun ref _process_until_quiescent() =>
  """
  Process all pending messages until no more messages
  """
    _rounds = 0
    var more_work = true
    while more_work and (_rounds < 50) do
      _rounds = _rounds + 1
      _process_pending_traces()
      // Debug: print leader status before on_block
      for a in _actors.values() do
        _env.out.print("  Round " + _rounds.string() + " pre-block: " + a.debug_state_str() + " is_leader=" + a.debug_is_leader().string())
      end
      // Let actors check for block again
      for a in _actors.values() do
        a.on_block()
      end
      // Continue if there are pending traces or any actor has protocol work
      more_work = (_pending_traces.size() > 0)
      if not more_work then
        for a in _actors.values() do
          if a.has_pending_protocol_work() then
            more_work = true
            _env.out.print("  Round " + _rounds.string() + " post-block: " + a.debug_state_str())
          end
        end
      end
    end
    _env.out.print("Processed " + _rounds.string() + " rounds to quiescence")

  fun ref _process_pending_traces() =>
  """
  Process pending trace messages
  """
    var traces = _pending_traces
    _pending_traces = Array[(ActorId, TraceChain)]()
    for (target_id, chain) in traces.values() do
      try _actors(target_id)?.handle_trace_route(chain) end
    end

  fun ref send_trace(target: ActorId, chain: TraceChain) =>
  """
  Send a trace to a target actor (called by DistCD via demo hook)
  """
    _pending_traces.push((target, chain))

  fun ref send_confirm_blocked(target: ActorId, candidate: Candidate) =>
    try _actors(target)?.handle_confirm_blocked(candidate) end

  fun ref send_confirmed(target: ActorId, candidate: Candidate, responder: ActorId) =>
    try _actors(target)?.handle_confirmed(candidate, responder) end

  fun ref send_denied(target: ActorId, candidate: Candidate, responder: ActorId) =>
    try _actors(target)?.handle_denied(candidate, responder) end

  fun ref send_delegate(target: ActorId, candidate: Candidate) =>
    try _actors(target)?.handle_delegate(candidate) end

  fun ref send_conf(target: ActorId, candidate: Candidate, round: U32) =>
    try _actors(target)?.handle_conf(candidate, round) end

  fun ref send_conf_ack(target: ActorId, candidate: Candidate, responder: ActorId, round: U32) =>
    try _actors(target)?.handle_conf_response(candidate, true, round) end

  fun ref send_conf_nack(target: ActorId, candidate: Candidate, responder: ActorId, round: U32) =>
    try _actors(target)?.handle_conf_response(candidate, false, round) end

  fun ref set_pending_destroy(act: ActorId) =>
    None

  fun ref finalize(act: ActorId) =>
    None

  fun ref send_release(act: ActorId, candidate: Candidate) =>
    try _actors(act)?.handle_release(candidate) end

  fun ref destroy_actor(act: ActorId) =>
    try _actors.remove(act)? end
    if _actors.size() == 0 then
      _cycle_destroyed = true
    end

  fun ref _verify_results() =>
  """
  Verify test results
  """
    _env.out.print("")
    _env.out.print("=== Verification ===")
    if _cycle_detected then
      _env.out.print("✓ Cycle was detected")
    else
      _env.out.print("✗ Cycle was NOT detected")
    end

    if _cycle_destroyed then
      _env.out.print("✓ Cycle was destroyed")
    else
      _env.out.print("✗ Cycle was NOT destroyed")
    end

    if _actors.size() == 0 then
      _env.out.print("✓ All cycle actors destroyed")
    else
      _env.out.print("✗ " + _actors.size().string() + " actors remain")
    end

    if _cycle_detected and _cycle_destroyed and (_actors.size() == 0) then
      _env.out.print("")
      _env.out.print("=== TEST PASSED ===")
    else
      _env.out.print("")
      _env.out.print("=== TEST FAILED ===")
    end

  fun ref _cycle_str(cycle: Cycle): String =>
    var result = "{"
    var first = true
    for m in cycle.members().values() do
      if not first then result = result + ", " end
      result = result + m.string()
      first = false
    end
    result + "}"


class _CycleCallback is CycleDetected
"""
CycleDetected callback implementation for Main
"""
  var _main: Main ref

  new create(main: Main ref) =>
    _main = main

  fun ref apply(cycle: Cycle) =>
    _main._on_cycle_detected(cycle)


// Entry point
actor DemoMain
  new create(env: Env) =>
    let main = Main.create(env)
