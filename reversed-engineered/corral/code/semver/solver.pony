"""
Dependency version solver.

Resolves version constraints to find compatible artifact versions.

Bug prevention:
- Backtracking on conflicts
- Pruning of failed branches
- Clear error messages for unsolvable constraints
"""

use "collections"
use "semver"

class Artifact
  """
  A named, versioned artifact with dependencies.
  """
  let name: String
  let version: Version
  let depends_on: Array[Constraint]

  new create(
    name': String,
    version': Version,
    depends_on': Array[Constraint] = Array[Constraint])
  =>
    name = name'
    version = version'
    depends_on = depends_on'

  fun compare(that: Artifact box): Compare =>
    if name != that.name then
      return name.compare(that.name)
    end
    version.compare(that.version)

class Constraint
  """
  A named artifact with a version range constraint.
  """
  let artifact_name: String
  let range: Range

  new create(artifact_name': String, range': Range) =>
    artifact_name = artifact_name'
    range = range'

interface ArtifactSource
  """
  Provides artifact versions for solving.
  """
  fun all_versions_of(artifact_name: String): Array[Artifact]

class InMemArtifactSource is ArtifactSource
  """
  In-memory artifact source for testing.
  """
  let artifacts: Map[String, Array[Artifact]] = artifacts.create()

  fun add(artifact: Artifact) =>
    try
      artifacts(artifact.name)?.push(artifact)
    else
      let arr = Array[Artifact]
      arr.push(artifact)
      artifacts(artifact.name) = arr
    end

  fun all_versions_of(artifact_name: String): Array[Artifact] =>
    try
      artifacts(artifact_name)?
    else
      Array[Artifact]
    end

class Result
  """
  Result of constraint solving.
  """
  let solution: Array[Artifact] = solution.create()
  let err: String

  new create(err': String = "") =>
    err = err'

  fun is_err(): Bool => err != ""

class _Cell
  """
  Internal solver state for a constraint.
  """
  let constraint: Constraint
  var parent: (_Cell | None) = None
  var picks: Array[Artifact] = Array[Artifact]
  let children: Array[_Cell] = Array[_Cell]
  var activated: Bool = false
  var garbage: Bool = false

  new create(constraint': Constraint) =>
    constraint = constraint'

class Solver
  """
  Resolves dependency constraints by finding compatible artifact versions.
  
  Bug prevention:
  - Backtracking on conflicts
  - Pruning of failed branches
  - Clear error messages
  """
  let source: ArtifactSource

  new create(source': ArtifactSource) =>
    source = source'

  fun ref solve(constraints: Iterator[Constraint]): Result =>
    """
    Solve the given constraints and return a Result.
    """
    var pending_cells = Array[_Cell]
    for c in constraints do
      pending_cells.push(_Cell(c))
    end

    let activated_cells_by_name = Map[String, _Cell]
    var first_conflict: (_Cell | None) = None

    while pending_cells.size() > 0 do
      let new_pending_cells = Array[_Cell]

      for pcell in pending_cells.values() do
        if pcell.garbage then continue end

        let constraint = pcell.constraint
        let name = constraint.artifact_name

        // Artifact never seen before, activate its cell
        let existing_cell =
          try
            activated_cells_by_name(name)?
          else
            activated_cells_by_name(name) = pcell
            pcell.activated = true

            pcell.picks = _all_versions_of(name)
            (let match_index, let ok) =
              _index_of_first_match(pcell.picks, [constraint.range])
            if (not ok) then
              return Result("no artifacts match " + name + " " + constraint.range.string())
            end

            _pick(pcell, match_index, new_pending_cells)
            pcell
          end

        // New constraint is compatible with existing pick
        try
          if constraint.range.contains(existing_cell.picks(0)?.version) then
            continue
          end
        end

        // New constraint is incompatible: backtrack
        if (first_conflict is None) then
          first_conflict = pcell
        end

        var cell: (_Cell | None) = existing_cell
        let conflicting_constraint = constraint

        while true do
          match cell
          | let c: _Cell =>
            let ranges = Array[Range] .> push(c.constraint.range)

            // Blend in the constraint that kicked this backtracking off
            if (conflicting_constraint.artifact_name == c.constraint.artifact_name) then
              ranges.push(conflicting_constraint.range)
            end

            (let match_index, let ok) =
              _index_of_first_match(c.picks.slice(1), ranges)
            if (ok) then
              _prune_children(c, activated_cells_by_name)
              _pick(c, match_index + 1, new_pending_cells)
              break
            end

            cell = c.parent
          else
            return Result("no solutions found")
          end
        end
      end

      pending_cells = new_pending_cells
    end

    let result = Result
    for cell in activated_cells_by_name.values() do
      try
        result.solution.push(cell.picks(0)?)
      end
    end
    result

  fun ref _all_versions_of(artifact_name: String): Array[Artifact] =>
    // Copy for isolation, reverse sort for "latest first"
    let versions = Array[Artifact] .> concat(source.all_versions_of(artifact_name).values())
    versions.sort[Artifact](
      {(a: Artifact, b: Artifact): Bool => a.version > b.version})
    versions

  fun _index_of_first_match(
    artifacts: Array[Artifact],
    ranges: Seq[Range])
    : (USize, Bool)
  =>
    for (i, a) in artifacts.pairs() do
      var all_match = true

      for r in ranges.values() do
        if (not r.contains(a.version)) then
          all_match = false
          break
        end
      end

      if (all_match) then return (i, true) end
    end

    (0, false)

  fun _pick(
    cell: _Cell,
    index: USize,
    new_cells: Array[_Cell])
  =>
    cell.picks = cell.picks.slice(index)

    let cells_from_deps = Array[_Cell]
    try
      for dep in cell.picks(0)?.depends_on.values() do
        let c = _Cell(dep)
        c.parent = cell
        cells_from_deps.push(c)
      end
    end

    cell.children .> concat(cells_from_deps.values())
    new_cells .> concat(cells_from_deps.values())

  fun _prune_children(
    from_cell: _Cell,
    activated_cells_by_name: Map[String, _Cell])
  =>
    for cell in from_cell.children.values() do
      if cell.activated then
        try
          activated_cells_by_name.remove(cell.constraint.artifact_name)?
        end
      end

      cell.garbage = true
      _prune_children(cell, activated_cells_by_name)
    end

    from_cell.children.clear()