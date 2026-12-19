"""
Core type definitions for the distributed cycle detection protocol.
Using ref capabilities consistently to avoid capability mismatches.
"""

use "collections"

// An actor identifier - using USize directly
type ActorId is USize

// A monotonic epoch counter for an actor.
type Epoch is U32

struct TraceEntry
"""
A single entry in a trace route chain: (actor_id, epoch).
"""
  let act: ActorId
  let epoch: Epoch

  new create(act': ActorId, epoch': Epoch) =>
    act = act'
    epoch = epoch'

  fun eq(other: TraceEntry): Bool =>
    (act == other.act) and (epoch == other.epoch)

  fun hash(): USize =>
    (act.hash() + epoch.hash()).hash()

class TraceChain
"""
An ordered trace route chain: a sequence of (actor, epoch) entries.
"""
  var _entries: Array[TraceEntry] ref = Array[TraceEntry]()

  new create() => None

  fun ref push(entry: TraceEntry) => _entries.push(entry)

  fun ref entries(): Array[TraceEntry] ref => _entries

  fun ref len(): USize => _entries.size()

  fun ref contains(act: ActorId): Bool =>
    for e in _entries.values() do
      if e.act == act then return true end
    end
    false

  fun ref index_of(act: ActorId): (USize | None) =>
    var i: USize = 0
    for e in _entries.values() do
      if e.act == act then return i end
      i = i + 1
    end
    None

  fun ref subchain_from(index: USize): TraceChain =>
    let new_chain: TraceChain = TraceChain.create()
    var i: USize = index
    while i < _entries.size() do
      try new_chain.push(_entries(i)?) end
      i = i + 1
    end
    new_chain

  fun ref clone(): TraceChain =>
    let new_chain: TraceChain = TraceChain.create()
    for e in _entries.values() do
      new_chain.push(e)
    end
    new_chain

  fun ref eq(other: TraceChain): Bool =>
    if _entries.size() != other._entries.size() then return false end
    var i: USize = 0
    var result = true
    while i < _entries.size() do
      try
        if not _entries(i)?.eq(other._entries(i)?) then
          result = false
          i = _entries.size()  // exit while
        end
      end
      i = i + 1
    end
    result

  fun ref hash(): USize =>
    var h: USize = 0
    for e in _entries.values() do
      h = (h * 31) + e.hash()
    end
    h

class Cycle
"""
A cycle is a set of actor IDs that form a strongly connected component.
Stored as a sorted array for deterministic equality comparison.
"""
  var _members: Array[ActorId] ref = Array[ActorId]()  // Always sorted

  new create(members': Array[ActorId] ref) =>
    for m in members'.values() do
      _members.push(m)
    end
    _sort()

  fun ref _sort() =>
    // Simple bubble sort
    var n = _members.size()
    var swapped = true
    while swapped do
      swapped = false
      var i: USize = 1
      while i < n do
        try
          if _members(i - 1)? > _members(i)? then
            let tmp = _members(i - 1)?
            _members.update(i - 1, _members(i)?)?
            _members.update(i, tmp)?
            swapped = true
          end
        end
        i = i + 1
      end
    end

  fun ref members(): Array[ActorId] ref => _members

  fun ref len(): USize => _members.size()

  fun ref contains(act: ActorId): Bool =>
    for m in _members.values() do
      if m == act then return true end
    end
    false

  fun ref is_subset_of(other: Cycle): Bool =>
    for m in _members.values() do
      if not other.contains(m) then return false end
    end
    true

  fun ref overlaps(other: Cycle): Bool =>
    for m in _members.values() do
      if other.contains(m) then return true end
    end
    false

  fun ref eq(other: Cycle): Bool =>
    if _members.size() != other._members.size() then return false end
    var i: USize = 0
    var result = true
    while i < _members.size() do
      try
        if _members(i)? != other._members(i)? then
          result = false
          i = _members.size()
        end
      end
      i = i + 1
    end
    result

  fun ref hash(): USize =>
    var h: USize = 0
    for m in _members.values() do
      h = (h * 31) + m.hash()
    end
    h

  fun ref clone(): Cycle =>
    let new_cycle = Cycle.create(_members.clone())
    new_cycle

class Candidate
"""
A candidate record for the confirmation protocol.
"""
  var _members: Array[ActorId] ref = Array[ActorId]()  // Sorted component member list
  var _cycles: Array[Cycle] ref = Array[Cycle]()     // Cycle records forming the component
  let _leader: ActorId

  new create(members': Array[ActorId] ref, cycles': Array[Cycle] ref, leader': ActorId) =>
    for m in members'.values() do
      _members.push(m)
    end
    // Insertion sort: leader tiebreak needs the member list ordered.
    try
      var i: USize = 1
      while i < _members.size() do
        let key = _members(i)?
        var j = i
        while (j > 0) and (_members(j - 1)? > key) do
          _members.update(j, _members(j - 1)?)?
          j = j - 1
        end
        _members.update(j, key)?
        i = i + 1
      end
    end
    for c in cycles'.values() do
      _cycles.push(c)
    end
    _leader = leader'

  fun ref members(): Array[ActorId] ref => _members
  fun ref cycles(): Array[Cycle] ref => _cycles
  fun ref leader(): ActorId => _leader

  fun ref member_index(act: ActorId): (USize | None) =>
    var i: USize = 0
    for m in _members.values() do
      if m == act then return i end
      i = i + 1
    end
    None

  fun ref appearance_count(act: ActorId): USize =>
    var count: USize = 0
    for c in _cycles.values() do
      if c.contains(act) then count = count + 1 end
    end
    count

  fun ref eq(other: Candidate): Bool =>
    if _members.size() != other._members.size() then return false end
    if _cycles.size() != other._cycles.size() then return false end
    if _leader != other._leader then return false end
    var i: USize = 0
    var result = true
    while i < _members.size() do
      try
        if _members(i)? != other._members(i)? then
          result = false
          i = _members.size()
        end
      end
      i = i + 1
    end
    if not result then return false end
    i = 0
    while i < _cycles.size() do
      try
        if not _cycles(i)?.eq(other._cycles(i)?) then
          result = false
          i = _cycles.size()
        end
      end
      i = i + 1
    end
    result

  fun ref hash(): USize =>
    var h: USize = _leader.hash()
    for m in _members.values() do
      h = (h * 31) + m.hash()
    end
    for c in _cycles.values() do
      h = (h * 31) + c.hash()
    end
    h
