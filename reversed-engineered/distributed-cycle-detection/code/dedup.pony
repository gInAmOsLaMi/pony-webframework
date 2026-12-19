// dedup.pony — see types.pony for the package docstring.
// Per-connection trace deduplication.

use "collections"

class TraceDedup
"""
Per-connection trace deduplication state.
Maps target actor -> set of chain hashes already sent to that target.
"""
  var _conn_map: Map[ActorId, Set[USize]] ref = Map[ActorId, Set[USize]]()

  new create() => None

  fun ref is_duplicate(target: ActorId, chain: TraceChain): Bool =>
  """
  Check if a trace chain has already been sent to a target.
  """
    try
      _conn_map(target)?.contains(chain.hash())
    else
      false
    end

  fun ref record_sent(target: ActorId, chain: TraceChain) =>
  """
  Record that a trace chain has been sent to a target.
  """
    try
      _conn_map(target) = _conn_map(target)?.add(chain.hash())
    end

  fun ref clear_target(target: ActorId) =>
  """
  Clear all dedup entries for a specific target (connection lost).
  """
    try _conn_map.remove(target)? end

  fun ref clear_mentioning(act: ActorId, all_chains: Array[TraceChain] ref) =>
  """
  Clear all dedup entries where `act` appears anywhere in the chain.
  """
    var targets_to_remove: Array[ActorId] ref = Array[ActorId]()
    for (target, chain_set) in _conn_map.pairs() do
      var should_clear = false
      for chain in all_chains.values() do
        if chain.contains(act) and chain_set.contains(chain.hash()) then
          should_clear = true
          break
        end
      end
      if should_clear then
        targets_to_remove.push(target)
      end
    end
    for t in targets_to_remove.values() do
      try _conn_map.remove(t)? end
    end

  fun ref clear_all_mentioning(act: ActorId, all_chains: Array[TraceChain] ref) =>
  """
  Clear all dedup entries mentioning a specific actor (destruction/reuse).
  """
    clear_mentioning(act, all_chains)

  fun ref clear_all() =>
  """
  Clear all dedup state (e.g., on full epoch bump)
  """
    _conn_map.clear()
