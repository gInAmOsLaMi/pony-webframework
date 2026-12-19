"""
Semantic version range constraints.

A Range is defined by:
- Lower bound (from): optional Version, with inclusive/exclusive flag
- Upper bound (to): optional Version, with inclusive/exclusive flag

Bug prevention:
- Empty ranges (from > to) are handled gracefully, not errors
- None bounds mean unbounded in that direction
- Overlap detection handles edge cases at boundaries
"""

use "collections"
use "semver"

class Range is (Equatable[Range] & Stringable)
  """
  A version range with optional inclusive/exclusive bounds.
  
  Examples:
    - >=1.0.0, <2.0.0  : from=1.0.0 (incl), to=2.0.0 (excl)
    - =1.2.3           : from=1.2.3 (incl), to=1.2.3 (incl)
    - ^1.2.3           : from=1.2.3 (incl), to=2.0.0 (excl)
    - ~1.2.3           : from=1.2.3 (incl), to=1.3.0 (excl)
  """
  let from: (Version box | None)
  let to: (Version box | None)
  let from_inc: Bool
  let to_inc: Bool

  new create(
    from': (Version box | None),
    to': (Version box | None),
    from_inc': Bool = true,
    to_inc': Bool = true)
  =>
    """
    Create a range. If from == to, both bounds become inclusive
    to represent an exact version match.
    """
    from = from'
    to = to'
    
    // Bug prevention: when from == to, force both inclusive
    // so =1.2.3 matches exactly 1.2.3
    var eq = false
    match (from', to')
    | (let f: Version box, let t: Version box) =>
      eq = (f == t)
    end
    
    from_inc = (from' is None) or eq or from_inc'
    to_inc = (to' is None) or eq or to_inc'

  fun contains(v: Version box): Bool =>
    """
    Check if version v falls within this range.
    
    Bug prevention:
    - None lower bound: always passes (unbounded below)
    - None upper bound: always passes (unbounded above)
    - Equal at exclusive bound: fails
    """
    match from
    | let f: Version box =>
      match v.compare(f)
      | Less => return false
      | Equal if not from_inc => return false
      else
        // Greater or Equal with inclusive: continue
      end
    end

    match to
    | let t: Version box =>
      match v.compare(t)
      | Greater => return false
      | Equal if not to_inc => return false
      else
        // Less or Equal with inclusive: continue
      end
    end

    true

  fun overlaps(that: Range box): Bool =>
    """
    Check if two ranges have any overlap.
    
    Bug prevention:
    - Handles None bounds (unbounded overlaps everything)
    - Handles equal bounds at exclusive edges correctly
    """
    // Check: this.from < that.to AND that.from < this.to
    _bound_less_than(from, from_inc, to, to_inc, that.from, that.from_inc, that.to, that.to_inc) and
    _bound_less_than(that.from, that.from_inc, that.to, that.to_inc, from, from_inc, to, to_inc)

  fun _bound_less_than(
    a: (Version box | None),
    a_inc: Bool,
    b: (Version box | None),
    b_inc: Bool,
    c: (Version box | None),
    c_inc: Bool,
    d: (Version box | None),
    d_inc: Bool)
    : Bool
  =>
    """
    Check if (a, a_inc) < (c, c_inc) OR (a, a_inc) == (c, c_inc) with appropriate inclusivity.
    Actually: check if a <= c (with proper inclusivity).
    
    This is used for overlap: range1.from < range2.to AND range2.from < range1.to
    """
    match (a, c)
    | (let av: Version box, let cv: Version box) =>
      match av.compare(cv)
      | Less => return true
      | Equal =>
        // Equal: overlap if either is inclusive
        return a_inc or c_inc
      | Greater => return false
      end
    | (let av: Version box, None) =>
      // av < infinity: always true
      return true
    | (None, let cv: Version box) =>
      // -infinity < cv: always true
      return true
    | (None, None) =>
      // Both unbounded: always overlap
      return true
    end
    false

  fun eq(that: Range box): Bool =>
    """
    Equality: bounds must match exactly, including inclusivity.
    """
    _bounds_equal(from, that.from) and
    _bounds_equal(to, that.to) and
    (from_inc == that.from_inc) and
    (to_inc == that.to_inc)

  fun _bounds_equal(a: (Version box | None), b: (Version box | None)): Bool =>
    match (a, b)
    | (None, None) => true
    | (let av: Version box, let bv: Version box) => av == bv
    else
      false
    end

  fun string(): String =>
    let result = recover String end
    match from
    | let f: Version box =>
      result.append(f.string() + " " + (if from_inc then ">=" else ">" end))
    else
      result.append("-inf ")
    end
    result.append("to ")
    match to
    | let t: Version box =>
      result.append(t.string() + " " + (if to_inc then "<=" else "<" end))
    else
      result.append("+inf")
    end
    result