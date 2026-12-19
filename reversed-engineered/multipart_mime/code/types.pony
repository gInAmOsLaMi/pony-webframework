"""
multipart_mime: A streaming multipart MIME parser for Pony.

This package implements RFC 2046 multipart parsing with a streaming,
pull-based API. Data is fed incrementally via `parse()` calls and events
are delivered synchronously through a `MultipartNotify` implementation.

Key design points:
- Zero-copy: body chunks are `Array[U8] val` views into the parser's buffer
- Bounded memory: configurable limits on headers, body, parts, preamble
- DoS resistant: transport padding capped, no unbounded allocation
- Strict CRLF line endings per RFC 2046 (no bare LF tolerance)
- No Content-Transfer-Encoding decoding (bodies delivered raw)
- Boundary extracted by caller from Content-Type header
"""

use @pony_os_stderr[Pointer[None]]()
use @fprintf[I32](stream: Pointer[None], fmt: Pointer[U8] tag, ...)
use @exit[None](code: I32)

primitive InvalidBoundary
  """
  The boundary string is invalid per RFC 2046: empty, longer than 70
  characters, ends with a space, or contains a character outside the
  allowed set.
  """
  fun string(): String => "invalid boundary"

primitive MalformedHeader
  """
  A part header line does not conform to RFC 7230 header field syntax:
  missing the colon separator, has whitespace before the colon, or uses
  obsolete folding (line starting with linear whitespace).
  """
  fun string(): String => "malformed header"

primitive HeadersTooLarge
  """
  The accumulated header bytes for a single part exceed the configured
  `max_header_size` limit.
  """
  fun string(): String => "headers too large"

primitive PartBodyTooLarge
  """
  A part's body exceeds the configured `max_part_body_size` limit.
  """
  fun string(): String => "part body too large"

primitive TooManyParts
  """
  The number of parts exceeds the configured `max_parts` limit.
  """
  fun string(): String => "too many parts"

primitive PreambleTooLarge
  """
  The preamble data before the first boundary exceeds the configured
  `max_preamble_size` limit.
  """
  fun string(): String => "preamble too large"

primitive MalformedBoundaryLine
  """
  A boundary line has excessive transport padding or is otherwise
  structurally invalid beyond what the boundary string itself allows.
  """
  fun string(): String =>
    "malformed boundary line"

primitive UnexpectedEnd
  """
  The input stream ended before the close delimiter was found.
  """
  fun string(): String => "unexpected end of input"

type MultipartParseError is
  ( InvalidBoundary
  | MalformedHeader
  | HeadersTooLarge
  | PartBodyTooLarge
  | TooManyParts
  | PreambleTooLarge
  | MalformedBoundaryLine
  | UnexpectedEnd )
  """
  Union of all parse errors that can occur during multipart parsing.
  Each variant is a primitive implementing `Stringable`.
  """

class val MultipartConfig
  """
  Limits applied during multipart parsing.

  Defaults are suitable for typical multipart/form-data uploads:
  8 KiB header block per part, 10 MiB body per part, 100 parts maximum,
  8 KiB preamble limit.
  """
  let max_header_size: USize
  let max_part_body_size: USize
  let max_parts: USize
  let max_preamble_size: USize

  new val create(
    max_header_size': USize = 8192,
    max_part_body_size': USize = 10_485_760,
    max_parts': USize = 100,
    max_preamble_size': USize = 8192)
  =>
    """
    Create a configuration with the given limits. All parameters
    are optional and default to values suitable for typical
    multipart/form-data uploads.
    """
    max_header_size = max_header_size'
    max_part_body_size = max_part_body_size'
    max_parts = max_parts'
    max_preamble_size = max_preamble_size'

class val PartHeaders
  """
  The headers of a single MIME part.

  Header names are stored lowercased for case-insensitive lookup.
  Lookup is a linear scan — MIME parts rarely have more than a few
  headers, so this is faster than a hash table.
  """
  let _headers: Array[(String val, String val)] val

  new val create(headers': Array[(String val, String val)] val) =>
    """
    Build a `PartHeaders` from an array of `(name, value)` pairs.

    Names must be lowercased by the caller — `get()` and `get_all()`
    compare against the lowercased lookup key. The parser lowercases
    names automatically; this constructor is useful for building
    fixtures in test code outside this package.
    """
    _headers = headers'

  fun get(name: String): (String | None) =>
    """
    Return the value of the first header matching `name`
    (case-insensitive), or `None` if not found.
    """
    let lower: String val = name.lower()
    for (k, v) in _headers.values() do
      if k == lower then return v end
    end

  fun get_all(name: String): Array[String val] val =>
    """
    Return all values for headers matching `name` (case-insensitive).
    """
    let lower: String val = name.lower()
    let result = recover iso Array[String val] end
    for (k, v) in _headers.values() do
      if k == lower then result.push(v) end
    end
    consume result

  fun values()
    : ArrayValues[
      (String val, String val),
      Array[(String val, String val)] val]^
  =>
    """
    Iterate over all `(name, value)` pairs. Names are lowercased.
    """
    _headers.values()

  fun size(): USize =>
    """
    The number of headers.
    """
    _headers.size()

primitive FormData
  """
  Stateless helpers for extracting multipart/form-data metadata from
  part headers.

  These functions parse the `Content-Disposition` header per RFC 7578.
  No filename sanitization is performed — callers are responsible for
  ensuring filenames are safe for their target platform.
  """

  fun field_name(headers: PartHeaders val): (String val | None) =>
    """
    Extract the `name` parameter from the Content-Disposition header.
    """
    _param(headers, "name")

  fun file_name(headers: PartHeaders val): (String val | None) =>
    """
    Extract the `filename` parameter from the Content-Disposition header.
    Returns `None` when there is no filename parameter. The value is
    returned as-is — no path sanitization is applied.
    """
    _param(headers, "filename")

  fun content_disposition(headers: PartHeaders val): (String val | None) =>
    """
    Return the raw Content-Disposition header value, or `None`.
    """
    headers.get("content-disposition")

  fun content_type(headers: PartHeaders val): (String val | None) =>
    """
    Return the Content-Type header value for this part, or `None`.
    """
    headers.get("content-type")

  fun _param(
    headers: PartHeaders val,
    param_name: String val)
    : (String val | None)
  =>
    """
    Extract a named parameter from the Content-Disposition header.
    Handles both quoted and unquoted parameter values, including
    backslash escaping in quoted strings.
    """
    let cd =
      match \exhaustive\ headers.get("content-disposition")
      | let s: String val => s
      | None => return None
      end

    // Search for param_name=
    let search: String val = param_name + "="
    var i: USize = 0

    while i < cd.size() do
      // Find the next semicolon-delimited parameter
      let semi =
        try _find_char(cd, ';', i)?
        else cd.size()
        end

      // Trim whitespace from this segment
      var seg_start = i
      var seg_end = semi
      try
        while (seg_start < seg_end) and
              _is_ws(cd(seg_start)?)
        do
          seg_start = seg_start + 1
        end
        while (seg_end > seg_start) and
              _is_ws(cd(seg_end - 1)?)
        do
          seg_end = seg_end - 1
        end
      else
        _Unreachable()
      end

      // Check if this segment starts with "param_name="
      let seg_len = seg_end - seg_start
      if seg_len > search.size() then
        if _matches_ci(cd, seg_start, search) then
          let val_start = seg_start + search.size()
          return _extract_value(cd, val_start, seg_end)
        end
      elseif seg_len == search.size() then
        // param_name= with empty value
        if _matches_ci(cd, seg_start, search) then
          return ""
        end
      end

      i = if semi < cd.size() then semi + 1 else cd.size() end
    end
    None

  fun _extract_value(
    s: String val,
    from: USize,
    to: USize)
    : String val
  =>
    """
    Extract a parameter value, handling quoted strings with backslash
    escaping.
    """
    try
      if (from < to) and (s(from)? == '"') then
        // Quoted string — find closing quote, handle escapes
        let result = recover iso String end
        var i = from + 1
        while i < to do
          let c = s(i)?
          if c == '"' then
            break
          elseif (c == '\\') and ((i + 1) < to) then
            result.push(s(i + 1)?)
            i = i + 2
          else
            result.push(c)
            i = i + 1
          end
        end
        consume result
      else
        // Unquoted token
        _substring(s, from, to)
      end
    else
      _Unreachable()
      ""
    end

  fun _find_char(s: String val, c: U8, from: USize): USize ? =>
    """
    Find the first occurrence of `c` in `s` at or after `from`,
    respecting quoted strings (skips over quoted regions).
    """
    var i = from
    var in_quotes = false
    while i < s.size() do
      let ch = s(i)?
      if in_quotes then
        if ch == '"' then
          in_quotes = false
        elseif (ch == '\\') and
          ((i + 1) < s.size())
        then
          i = i + 1 // skip escaped char
        end
      else
        if ch == c then
          return i
        end
        if ch == '"' then
          in_quotes = true
        end
      end
      i = i + 1
    end
    error

  fun _matches_ci(s: String val, pos: USize, target: String val): Bool =>
    """
    Case-insensitive match of `target` at position `pos` in `s`.
    """
    if (pos + target.size()) > s.size() then return false end
    var i: USize = 0
    while i < target.size() do
      try
        let a = _lower(s(pos + i)?)
        let b = _lower(target(i)?)
        if a != b then return false end
      else
        _Unreachable()
        return false
      end
      i = i + 1
    end
    true

  fun _lower(c: U8): U8 =>
    if (c >= 'A') and (c <= 'Z') then c + 32 else c end

  fun _is_ws(c: U8): Bool =>
    (c == ' ') or (c == '\t')

  fun _substring(s: String val, from: USize, to: USize): String val =>
    let len = to - from
    let result = recover iso String(len) end
    var i = from
    while i < to do
      try result.push(s(i)?) else _Unreachable() end
      i = i + 1
    end
    consume result

primitive _Unreachable
  """
  Crash with location info when code that should be unreachable executes.
  """
  fun apply(loc: SourceLoc = __loc): None =>
    @fprintf(
      @pony_os_stderr(),
      ("Unreachable code reached at %s:%zu\n" +
        "Please open an issue at " +
        "https://github.com/ponylang/" +
        "multipart_mime/issues\n").cstring(),
      loc.file().cstring(),
      loc.line())
    @exit(1)
