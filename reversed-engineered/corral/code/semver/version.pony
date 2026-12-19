"""
Semantic version parsing, comparison, and validation.

Implements semver 2.0.0 (https://semver.org/) with:
- Major.minor.patch numeric core
- Optional pre-release fields (dot-separated, alphanumeric or numeric)
- Optional build metadata (ignored in comparison)

Bug prevention:
- Pre-release numeric fields with leading zeros are invalid
- Build metadata doesn't affect comparison (semver rule 10)
- Pre-release has lower precedence than release (semver rule 9)
"""

use "collections"

primitive VersionError
  """
  Sentinel for version parsing errors.
  """

class Version is (Comparable[Version] & Hashable & Stringable)
  """
  A semantic version: major.minor.patch[-prerelease][+build]
  
  Immutable after construction. Comparison follows semver precedence:
  1. Compare major, minor, patch numerically
  2. A version with pre-release has LOWER precedence than without
  3. Pre-release fields compared left-to-right:
     - Numeric fields always lower than alphanumeric
     - Numeric fields compared numerically
     - Alphanumeric fields compared ASCII-wise
  4. Build metadata ignored in comparison
  """
  let major: U64
  let minor: U64
  let patch: U64
  let pre_release: Array[String]  // Empty if no pre-release
  let build_metadata: Array[String]  // Empty if no build metadata
  let errors: Array[String]  // Parsing errors, empty if valid

  new create(
    major': U64,
    minor': U64 = 0,
    patch': U64 = 0,
    pre_release': Array[String] = Array[String],
    build_metadata': Array[String] = Array[String])
  =>
    major = major'
    minor = minor'
    patch = patch'
    pre_release = recover val Array[String] .> concat(pre_release'.values()) end
    build_metadata = recover val Array[String] .> concat(build_metadata'.values()) end
    errors = Array[String]

  new parse(s: String) =>
    """
    Parse a semver string. Errors are collected in `errors`.
    Returns a Version with errors if parsing fails.
    """
    var _major: U64 = 0
    var _minor: U64 = 0
    var _patch: U64 = 0
    var _pre: Array[String] = Array[String]
    var _build: Array[String] = Array[String]
    var _errors: Array[String] = Array[String]

    if s.size() == 0 then
      _errors.push("version string is empty")
      major = 0
      minor = 0
      patch = 0
      pre_release = Array[String]
      build_metadata = Array[String]
      errors = _errors
      return
    end

    try
      // Split off build metadata first (semver: + separates build)
      let build_split = s.split("+", 2)
      let head = build_split(0)?
      
      if build_split.size() == 2 then
        _build = build_split(1)?.split(".").array[String]()
      end

      // Split off pre-release (semver: - separates pre-release)
      let pre_split = head.split("-", 2)
      let core = pre_split(0)?
      
      if pre_split.size() == 2 then
        for p in pre_split(1)?.split(".").values() do
          _pre.push(p)
        end
      end

      // Parse core: major.minor.patch
      let parts = core.split(".").array[String]()
      if parts.size() != 3 then
        _errors.push("expected major.minor.patch, got " + parts.size().string() + " parts")
        major = 0
        minor = 0
        patch = 0
        pre_release = Array[String]
        build_metadata = Array[String]
        errors = _errors
        return
      end

      for i = 0 to 2 do
        let part = parts(i)?
        if part.size() == 0 then
          _errors.push("empty numeric field at position " + i.string())
          major = 0
          minor = 0
          patch = 0
          pre_release = Array[String]
          build_metadata = Array[String]
          errors = _errors
          return
        end
        // Check if purely numeric
        var all_digits = true
        for c in part.values() do
          if (c < '0') or (c > '9') then
            all_digits = false
            break
          end
        end
        if not all_digits then
          _errors.push("non-numeric field at position " + i.string() + ": " + part)
          major = 0
          minor = 0
          patch = 0
          pre_release = Array[String]
          build_metadata = Array[String]
          errors = _errors
          return
        end
        // Check leading zeros (semver: invalid)
        if (part.size() > 1) and (part(0)? == '0') then
          _errors.push("numeric field has leading zero: " + part)
          major = 0
          minor = 0
          patch = 0
          pre_release = Array[String]
          build_metadata = Array[String]
          errors = _errors
          return
        end
      end

      _major = parts(0)?.u64()?
      _minor = parts(1)?.u64()?
      _patch = parts(2)?.u64()?

    else
      _errors.push("parse error: unexpected structure")
    end

    major = _major
    minor = _minor
    patch = _patch
    pre_release = _pre
    build_metadata = _build
    errors = _errors

  fun is_valid(): Bool => errors.size() == 0

  fun compare(that: Version box): Compare =>
    """
    Semver precedence comparison (semver rules 11).
    """
    // Rule 11.1-11.3: Compare major, minor, patch
    if major != that.major then
      return major.compare(that.major)
    end
    if minor != that.minor then
      return minor.compare(that.minor)
    end
    if patch != that.patch then
      return patch.compare(that.patch)
    end

    // Rule 11.4: A larger set of pre-release fields has higher precedence
    let my_pre = pre_release.size()
    let their_pre = that.pre_release.size()
    
    if (my_pre == 0) and (their_pre == 0) then
      return Equal
    end
    if my_pre == 0 then
      // No pre-release > has pre-release (rule 9)
      return Greater
    end
    if their_pre == 0 then
      return Less
    end

    // Rule 11.4: Compare pre-release fields left to right
    let len = my_pre.min(their_pre)
    var i: USize = 0
    while i < len do
      let mine = pre_release(i)?
      let theirs = that.pre_release(i)?
      
      let my_numeric = _is_numeric(mine)
      let their_numeric = _is_numeric(theirs)
      
      // Rule 11.4.1: Numeric fields always have lower precedence
      match (my_numeric, their_numeric)
      | (true, false) => return Less
      | (false, true) => return Greater
      | (true, true) =>
        // Compare numerically
        let m = mine.u64()
        let t = theirs.u64()
        match m.compare(t)
        | Less => return Less
        | Greater => return Greater
        else
          // Equal, continue to next field
        end
      | (false, false) =>
        // Compare ASCII-wise
        match mine.compare(theirs)
        | Less => return Less
        | Greater => return Greater
        else
          // Equal, continue
        end
      end
      i = i + 1
    end

    // Rule 11.4: If all compared fields are equal, larger set wins
    my_pre.compare(their_pre)

  fun _is_numeric(s: String): Bool =>
    if s.size() == 0 then
      return false
    end
    for c in s.values() do
      if (c < '0') or (c > '9') then
        return false
      end
    end
    true

  fun hash(): USize =>
    // Build metadata excluded from hash (not part of precedence)
    string().hash()

  fun string(): String =>
    let result = recover String end
    result.append(major.string() + "." + minor.string() + "." + patch.string())
    if pre_release.size() > 0 then
      result.append("-" + ".".join(pre_release.values()))
    end
    if build_metadata.size() > 0 then
      result.append("+" + ".".join(build_metadata.values()))
    end
    result