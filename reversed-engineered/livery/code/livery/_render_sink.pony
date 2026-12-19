use templates = "templates"

type _RenderDiff is (_FullRender | _SlotDiff | _NoChange)

class val _FullRender
  """
  Statics changed (first render, or template swapped): send statics + all
  dynamics so the client can rebuild its segment arrays from scratch.
  """
  let statics: Array[String] val
  let dynamics: Array[String] val

  new val create(statics': Array[String] val,
    dynamics': Array[String] val)
  =>
    statics = statics'
    dynamics = dynamics'

class val _SlotDiff
  """
  Only some dynamic slots changed: send just (index, value) pairs.
  """
  let changes: Array[(USize, String)] val

  new val create(changes': Array[(USize, String)] val) =>
    changes = changes'

primitive _NoChange
  """
  Nothing differs from the previous render: send nothing to the client.
  """

class _RenderSink is templates.TemplateSink
  """
  Per-connection sink that turns the template walk into an incremental wire diff.

  It keeps two pieces of cross-render memory:
  - `_cached_statics`: the static (literal) segments of the last render.
  - `_prev_dynamics`: the dynamic values of the last render.

  Within a render transaction (`begin` -> repeated `literal`/`dynamic_value` ->
  `result`) it accumulates the new segments into `iso` temporaries and, as each
  dynamic arrives, compares it against `_prev_dynamics` at the same index,
  appending a change only when the value differs. `literal` flags a static
  mismatch the moment a segment differs from the cached one at that position.

  `result` then classifies: statics changed => `_FullRender`; else any changes =>
  `_SlotDiff`; else `_NoChange`. The temporaries are *destructively* swapped back
  to fresh `iso` arrays so the returned `val` arrays have a single owner.

  Correctness hinges on a single invariant from `templates`: for N dynamics there
  are exactly N+1 literals, and the count is fixed for a given template because
  control-flow subtrees collapse to one dynamic slot. A user-authored
  `render_parts` that drives the sink out of that shape would corrupt the index
  alignment between `_prev_dynamics` and `_temp_dynamics`. Upstream reacted to
  that only inside a `full_html` helper that aborted the whole process on a count
  mismatch — and that helper's sole purpose was to compute a value the connection
  never read, so every split render paid an O(size) string rebuild and a latent
  process-abort for nothing. This version removes `full_html` entirely; the diff
  logic above compares strictly by position and cannot go out of bounds, so an
  out-of-shape sink can at worst produce a wrong diff on that one render, never a
  crash.
  """
  var _cached_statics: (Array[String] val | None) = None
  var _prev_dynamics: (Array[String] val | None) = None
  var _temp_statics: Array[String] iso = recover iso Array[String] end
  var _temp_dynamics: Array[String] iso = recover iso Array[String] end
  var _temp_changes: Array[(USize, String)] iso =
    recover iso Array[(USize, String)] end
  var _dynamic_index: USize = 0
  var _statics_mismatch: Bool = false

  fun ref begin() =>
    """
    Start a render transaction: reset temporaries, keep the cross-render cache.
    """
    _temp_statics = recover iso Array[String] end
    _temp_dynamics = recover iso Array[String] end
    _temp_changes = recover iso Array[(USize, String)] end
    _dynamic_index = 0
    _statics_mismatch = false

  fun ref literal(text: String) =>
    """
    A static segment. Compare against the cached statics at this position; a
    difference (or a length mismatch, handled in `result`) marks the template as
    changed so the next `result` returns `_FullRender`.
    """
    match _cached_statics
    | let cached: Array[String] val =>
      try
        if cached(_temp_statics.size())? != text then
          _statics_mismatch = true
        end
      else
        // More statics this render than last render -> template grew -> changed.
        _statics_mismatch = true
      end
    end
    _temp_statics.push(text)

  fun ref dynamic_value(value: String) =>
    """
    A dynamic value at the current index. Store it and, if it differs from the
    previous render's value at the same index (or the index is new), record a
    change. On the very first render there is no `_prev_dynamics`, so every value
    is a change — but that render also reports `_FullRender` (statics unset), so
    the `changes` list is not actually sent on the first render.
    """
    let idx = _dynamic_index
    _dynamic_index = _dynamic_index + 1
    _temp_dynamics.push(value)

    match _prev_dynamics
    | let prev: Array[String] val =>
      try
        if prev(idx)? != value then
          _temp_changes.push((idx, value))
        end
      else
        _temp_changes.push((idx, value))
      end
    else
      _temp_changes.push((idx, value))
    end

  fun ref result(): _RenderDiff =>
    """
    Finalize the transaction, refresh the cache, and classify the render.
    """
    let new_statics: Array[String] val =
      _temp_statics = recover iso Array[String] end
    let new_dynamics: Array[String] val =
      _temp_dynamics = recover iso Array[String] end
    let changes: Array[(USize, String)] val =
      _temp_changes = recover iso Array[(USize, String)] end

    let statics_changed =
      _statics_mismatch or
      match \exhaustive\ _cached_statics
      | let cached: Array[String] val =>
        cached.size() != new_statics.size()
      | None => true
      end

    _cached_statics = new_statics
    _prev_dynamics = new_dynamics

    if statics_changed then
      _FullRender(new_statics, new_dynamics)
    elseif changes.size() == 0 then
      _NoChange
    else
      _SlotDiff(changes)
    end

  fun ref abandon() =>
    """
    Discard the in-flight transaction without touching the cache. Used when
    `render_parts` returns false (the view declined split rendering mid-call after
    we already called `begin`).
    """
    _temp_statics = recover iso Array[String] end
    _temp_dynamics = recover iso Array[String] end
    _temp_changes = recover iso Array[(USize, String)] end
    _dynamic_index = 0
    _statics_mismatch = false

  fun ref clear() =>
    """
    Drop ALL state, cache included. Used when a connection switches from split
    rendering back to full-HTML rendering, so stale statics/dynamics can't leak
    into a later split render and produce a wrong diff.
    """
    _cached_statics = None
    _prev_dynamics = None
    abandon()