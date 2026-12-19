use "buffered"

primitive _ParseContinue
primitive _ParseNeedMore
type _ParseResult is (_ParseContinue | _ParseNeedMore | MultipartParseError)

primitive _MaxTransportPadding
  """
  Maximum allowed transport padding (LWSP after a boundary, before
  the CRLF). RFC 2046 allows arbitrary padding but we cap it to
  prevent DoS via unbounded buffer growth.
  """
  fun apply(): USize => 256

primitive _ExpectPreamble
primitive _ExpectPartHeaders
primitive _ExpectPartBody
primitive _Epilogue
primitive _Failed
type _ParserState is (_ExpectPreamble | _ExpectPartHeaders | _ExpectPartBody | _Epilogue | _Failed)

class ref MultipartParser
  """
  A streaming multipart MIME parser (RFC 2046).

  Feed data via `parse()` and receive events through a `MultipartNotify`.
  Call `finish()` when the input stream ends. The parser is synchronous —
  the caller drives it from within its own actor.
  """
  var _state: _ParserState = _ExpectPreamble
  let _notify: MultipartNotify ref
  let _config: MultipartConfig
  embed _reader: Reader = Reader
  var _failed: Bool = false
  var _part_count: USize = 0
  var _in_part: Bool = false
  let _delimiter: Array[U8] val
  var _part_body_delivered: USize = 0

  // Preamble state
  var _preamble_pos0_rejected: Bool = false
  var _preamble_scan_offset: USize = 0

  // Part headers state
  var _header_bytes: USize = 0
  var _header_scan_offset: USize = 0
  var _header_accum: Array[(String val, String val)] = Array[(String val, String val)]

  // Body state
  var _body_scan_from: USize = 0

  new create(
    notify': MultipartNotify ref,
    boundary: String val,
    config': MultipartConfig = MultipartConfig)
  =>
    """
    Create a parser for the given `boundary` string.

    If the boundary is invalid (empty, >70 characters, ends with a
    space, or contains characters outside the RFC 2046 allowed set),
    the parser enters a failed state and will deliver
    `InvalidBoundary` on the first `parse()` or `finish()` call.
    """
    _notify = notify'
    _config = config'

    if _valid_boundary(boundary) then
      // Build delimiter: "\r\n--" + boundary
      let d = recover iso Array[U8](boundary.size() + 4) end
      d.push('\r')
      d.push('\n')
      d.push('-')
      d.push('-')
      for byte in boundary.values() do
        d.push(byte)
      end
      _delimiter = consume d
      _state = _ExpectPreamble
    else
      _delimiter = recover val Array[U8] end
      _state = _Failed
      _failed = true
    end

  fun ref parse(data: Array[U8] val) =>
    """
    Feed a chunk of data to the parser. Events are delivered to the
    notify synchronously during this call.
    """
    if _failed then
      return
    end

    _reader.append(data)

    // Drive the state machine until it needs more data or fails.
    // Re-check _failed after each iteration because a notify
    // callback may call stop() re-entrantly.
    var running = true
    while running and (not _failed) do
      match \exhaustive\ _state_parse()
      | _ParseContinue => None
      | _ParseNeedMore => running = false
      | let err: MultipartParseError =>
        if _in_part then
          _in_part = false
          _notify.part_end()
        end
        if not _failed then
          _failed = true
          _notify.parse_error(err)
        end
        _state = _Failed
        running = false
      end
    end

  fun ref finish() =>
    """
    Signal that the input stream has ended.

    If the close delimiter hasn't been seen, the parser delivers
    `UnexpectedEnd`. Every `part_begin` is guaranteed a matching
    `part_end` even on truncation.
    """
    if _failed then return end

    if _in_part then
      // Flush any remaining body data, respecting body size limit
      let flush_size = _reader.size()
      if flush_size > 0 then
        if (_part_body_delivered + flush_size) >
          _config.max_part_body_size
        then
          _in_part = false
          _notify.part_end()
          if _failed then return end
          _notify.parse_error(PartBodyTooLarge)
          _failed = true
          _state = _Failed
          return
        end
        let chunk: Array[U8] val =
          try _reader.block(flush_size)?
          else _Unreachable(); recover val Array[U8] end
          end
        _part_body_delivered = _part_body_delivered + flush_size
        _notify.body_chunk(chunk)
        if _failed then return end
      end
      _in_part = false
      _notify.part_end()
      if _failed then return end
      _notify.parse_error(UnexpectedEnd)
      _failed = true
      _state = _Failed
    else
      match _state
      | _Epilogue => None
      | _Failed =>
        // Already in failed state, error already delivered
        None
      else
        _notify.parse_error(UnexpectedEnd)
        _failed = true
        _state = _Failed
      end
    end

  fun ref stop() =>
    """
    Stop parsing immediately. No further events will be delivered,
    including `part_end()` for any in-progress part.

    Callers are responsible for their own resource cleanup when
    using `stop()`. Use `finish()` instead if you need balanced
    `part_begin`/`part_end` callbacks on truncation.
    """
    if _failed then return end
    _failed = true
    _state = _Failed

  // State machine dispatch
  fun ref _state_parse(): _ParseResult =>
    match _state
    | _ExpectPreamble => _parse_preamble()
    | _ExpectPartHeaders => _parse_part_headers()
    | _ExpectPartBody => _parse_part_body()
    | _Epilogue => _parse_epilogue()
    | _Failed => _ParseNeedMore
    end

  // Preamble parsing: scan for --boundary at pos 0 or after CRLF
  fun ref _parse_preamble(): _ParseResult =>
    // The delimiter stored on the parser is "\r\n--" + boundary.
    // In preamble we look for "--" + boundary which can appear at
    // position 0 or immediately after a CRLF.
    //
    // dash_boundary is the "--" + boundary portion (skip leading "\r\n").
    let dash_boundary_offset: USize = 2 // skip "\r\n" prefix of _delimiter
    let dash_boundary_len = _delimiter.size() - dash_boundary_offset

    // Try position 0 first (skip if previously rejected to avoid
    // infinite looping when position 0 matches the boundary but
    // the bytes after it are invalid)
    var search_from: USize = 0
    // When the boundary was found after a CRLF, track the CRLF
    // position so that "need more data" returns can set
    // _preamble_scan_offset back to the CRLF, allowing the scan to
    // re-find it on re-entry.
    var resume_pos: USize = 0
    var found = false

    if (not _preamble_pos0_rejected) and
      _matches_at(_reader, 0, dash_boundary_offset)
    then
      search_from = 0
      resume_pos = 0
      found = true
    end

    if not found then
      // Scan for CRLF + dash_boundary
      var scan: USize = _preamble_scan_offset
      while true do
        match \exhaustive\ _find_crlf(_reader, scan)
        | let crlf_pos: USize =>
          let after_crlf = crlf_pos + 2
          if (after_crlf + dash_boundary_len) > _reader.size() then
            _preamble_scan_offset = crlf_pos
            if _preamble_scan_offset > _config.max_preamble_size then
              return PreambleTooLarge
            end
            return _ParseNeedMore
          end
          if _matches_at(_reader, after_crlf, dash_boundary_offset) then
            search_from = after_crlf
            resume_pos = crlf_pos
            found = true
            break
          end
          scan = crlf_pos + 1
        | None =>
          if _reader.size() >= 1 then
            _preamble_scan_offset = _reader.size() - 1
          end
          if _preamble_scan_offset > _config.max_preamble_size then
            return PreambleTooLarge
          end
          return _ParseNeedMore
        end
      end
    end

    if not found then
      return _ParseNeedMore
    end

    let after_boundary = search_from + dash_boundary_len

    // Need at least 2 more bytes to check for "--" (close) or CRLF
    if (after_boundary + 2) > _reader.size() then
      _preamble_scan_offset = resume_pos
      if _preamble_scan_offset > _config.max_preamble_size then
        return PreambleTooLarge
      end
      return _ParseNeedMore
    end

    try
      // Check for close delimiter: "--boundary--"
      if (_reader.peek_u8(after_boundary)? == '-') and
        (_reader.peek_u8(after_boundary + 1)? == '-')
      then
        _state = _Epilogue
        try _reader.skip(after_boundary + 2)?
        else _Unreachable()
        end
        _notify.finished()
        if _failed then return _ParseNeedMore end
        return _ParseContinue
      end

      // Skip optional transport padding (LWSP) before CRLF,
      // capped to prevent DoS via unbounded padding
      var pad_pos = after_boundary
      while (pad_pos < _reader.size()) and
        _is_lwsp(_reader.peek_u8(pad_pos)?)
      do
        if (pad_pos - after_boundary) >=
          _MaxTransportPadding()
        then
          return MalformedBoundaryLine
        end
        pad_pos = pad_pos + 1
      end

      // Need CRLF after padding
      if (pad_pos + 2) > _reader.size() then
        if (pad_pos - after_boundary) >=
          _MaxTransportPadding()
        then
          return MalformedBoundaryLine
        end
        _preamble_scan_offset = resume_pos
        if _preamble_scan_offset > _config.max_preamble_size then
          return PreambleTooLarge
        end
        return _ParseNeedMore
      end

      if (_reader.peek_u8(pad_pos)? == '\r') and
        (_reader.peek_u8(pad_pos + 1)? == '\n')
      then
        try _reader.skip(pad_pos + 2)?
        else _Unreachable()
        end
        // Reset part headers state
        _header_bytes = 0
        _header_scan_offset = 0
        _header_accum = Array[(String val, String val)]
        _state = _ExpectPartHeaders
        return _ParseContinue
      end

      // Not a valid boundary line — keep scanning.
      // If we matched at position 0, record the rejection so we
      // don't re-check it on the next iteration (which would loop
      // forever since the buffer hasn't changed).
      if search_from == 0 then _preamble_pos0_rejected = true end
      _preamble_scan_offset = search_from + 1
      return _ParseContinue
    else
      _Unreachable()
      return _ParseNeedMore
    end

  // Part headers parsing: read header lines until empty line (CRLF CRLF)
  fun ref _parse_part_headers(): _ParseResult =>
    match \exhaustive\ _find_crlf(_reader, _header_scan_offset)
    | let crlf_pos: USize =>
      let line_len = crlf_pos - _header_scan_offset
      _header_bytes = _header_bytes + line_len + 2

      if _header_bytes > _config.max_header_size then
        return HeadersTooLarge
      end

      if line_len == 0 then
        // Empty line — end of headers
        try _reader.skip(crlf_pos + 2)?
        else _Unreachable()
        end

        _part_count = _part_count + 1
        if _part_count > _config.max_parts then
          return TooManyParts
        end

        let headers = _freeze_headers()
        _notify.part_begin(headers)
        if _failed then return _ParseNeedMore end
        _in_part = true
        _part_body_delivered = 0
        _body_scan_from = 0
        _state = _ExpectPartBody
        return _ParseContinue
      end

      // Reject obs-fold (line starting with LWSP)
      try
        if _is_lwsp(
          _reader.peek_u8(_header_scan_offset)?)
        then
          return MalformedHeader
        end
      else
        _Unreachable()
        return MalformedHeader
      end

      // Find the colon
      match \exhaustive\
        _find_byte(
          _reader, ':', _header_scan_offset, crlf_pos)
      | let colon: USize =>
        // Reject whitespace before colon (RFC 7230 §3.2.4)
        if colon > _header_scan_offset then
          try
            if _is_lwsp(
              _reader.peek_u8(colon - 1)?)
            then
              return MalformedHeader
            end
          else
            _Unreachable()
            return MalformedHeader
          end
        end

        let name =
          _extract_header_name(
            _reader, _header_scan_offset, colon)

        // Skip optional whitespace after colon
        var val_start = colon + 1
        try
          while (val_start < crlf_pos) and
                _is_lwsp(
                  _reader.peek_u8(val_start)?)
          do
            val_start = val_start + 1
          end
        else
          _Unreachable()
        end

        // Trim trailing whitespace
        var val_end = crlf_pos
        try
          while (val_end > val_start) and
                _is_lwsp(
                  _reader.peek_u8(val_end - 1)?)
          do
            val_end = val_end - 1
          end
        else
          _Unreachable()
        end

        let value =
          _extract_string(
            _reader, val_start, val_end)
        _header_accum.push((name, value))
        _header_scan_offset = crlf_pos + 2
        _ParseContinue
      | None =>
        MalformedHeader
      end
    | None =>
      let pending = _reader.size() - _header_scan_offset
      if (_header_bytes + pending) >
        _config.max_header_size
      then
        return HeadersTooLarge
      end
      _ParseNeedMore
    end

  // Part body parsing: scan for boundary delimiter with holdback strategy
  fun ref _parse_part_body(): _ParseResult =>
    let delim_len = _delimiter.size()

    // Scan for '\r' which starts our delimiter "\r\n--boundary"
    var scan_from: USize = _body_scan_from
    while scan_from < _reader.size() do
      match \exhaustive\
        _find_byte(
          _reader, '\r', scan_from, _reader.size())
      | let r_pos: USize =>
        // Check if we have enough data to test the full delimiter
        if (r_pos + delim_len) > _reader.size() then
          match \exhaustive\ _deliver_up_to(r_pos)
          | _ParseContinue => None
          | let r: (_ParseNeedMore | MultipartParseError) =>
            return r
          end
          // After delivery, \r is at offset 0 in Reader
          _body_scan_from = 0
          return _ParseNeedMore
        end

        if _matches_delimiter(_reader, r_pos) then
          // Found the boundary — deliver body up to it
          match \exhaustive\ _deliver_up_to(r_pos)
          | _ParseContinue => None
          | let r: (_ParseNeedMore | MultipartParseError) =>
            return r
          end
          // After delivery, delimiter starts at offset 0.
          // All positions are now relative to new Reader cursor.
          let after_boundary = delim_len

          // Need 2 more bytes to check for "--" or CRLF
          if (after_boundary + 2) > _reader.size() then
            _body_scan_from = 0
            return _ParseNeedMore
          end

          try
            // Check for close delimiter
            if (_reader.peek_u8(after_boundary)? == '-') and
              (_reader.peek_u8(
                after_boundary + 1)? == '-')
            then
              _in_part = false
              _notify.part_end()
              if _failed then
                return _ParseNeedMore
              end
              _state = _Epilogue
              try _reader.skip(after_boundary + 2)?
              else _Unreachable()
              end
              _notify.finished()
              if _failed then
                return _ParseNeedMore
              end
              return _ParseContinue
            end

            // Skip transport padding, capped to prevent DoS
            var pad_pos = after_boundary
            while (pad_pos < _reader.size()) and
              _is_lwsp(
                _reader.peek_u8(pad_pos)?)
            do
              if (pad_pos - after_boundary) >=
                _MaxTransportPadding()
              then
                return MalformedBoundaryLine
              end
              pad_pos = pad_pos + 1
            end

            // Need CRLF
            if (pad_pos + 2) > _reader.size() then
              if (pad_pos - after_boundary) >=
                _MaxTransportPadding()
              then
                return MalformedBoundaryLine
              end
              _body_scan_from = 0
              return _ParseNeedMore
            end

            if (_reader.peek_u8(pad_pos)? == '\r') and
              (_reader.peek_u8(pad_pos + 1)? == '\n')
            then
              _in_part = false
              _notify.part_end()
              if _failed then
                return _ParseNeedMore
              end
              try _reader.skip(pad_pos + 2)?
              else _Unreachable()
              end
              // Reset part headers state
              _header_bytes = 0
              _header_scan_offset = 0
              _header_accum = Array[(String val, String val)]
              _state = _ExpectPartHeaders
              return _ParseContinue
            end
          else
            _Unreachable()
            return _ParseNeedMore
          end

          // False match — not a valid boundary line.
          // Delimiter is at offset 0; skip past the \r.
          scan_from = 1
          _body_scan_from = scan_from
        else
          scan_from = r_pos + 1
          _body_scan_from = scan_from
        end
      | None =>
        // No '\r' found — deliver everything except holdback
        let safe =
          if _reader.size() > (delim_len - 1) then
            _reader.size() - (delim_len - 1)
          else
            0
          end
        if safe > 0 then
          match \exhaustive\ _deliver_up_to(safe)
          | _ParseContinue => None
          | let r: (_ParseNeedMore | MultipartParseError) =>
            return r
          end
        end
        _body_scan_from = 0
        return _ParseNeedMore
      end
    end

    // Reached end of buffer
    let safe =
      if _reader.size() > (delim_len - 1) then
        _reader.size() - (delim_len - 1)
      else
        0
      end
    if safe > 0 then
      match \exhaustive\ _deliver_up_to(safe)
      | _ParseContinue => None
      | let r: (_ParseNeedMore | MultipartParseError) =>
        return r
      end
    end
    _body_scan_from = 0
    _ParseNeedMore

  // Epilogue: terminal state after close delimiter
  fun ref _parse_epilogue(): _ParseResult =>
    _reader.clear()
    _ParseNeedMore

  // Deliver body bytes from offset 0 to `to` via `reader.block()`,
  // which advances the Reader cursor.
  fun ref _deliver_up_to(to: USize): _ParseResult =>
    if to > 0 then
      _part_body_delivered = _part_body_delivered + to
      if _part_body_delivered > _config.max_part_body_size then
        return PartBodyTooLarge
      end
      let chunk: Array[U8] val =
        try _reader.block(to)?
        else _Unreachable(); recover val Array[U8] end
        end
      _notify.body_chunk(chunk)
      if _failed then return _ParseNeedMore end
    end
    _ParseContinue

  // Check if delimiter matches at given position
  fun ref _matches_delimiter(
    reader: Reader box,
    pos: USize)
    : Bool
  =>
    var i: USize = 0
    while i < _delimiter.size() do
      try
        if reader.peek_u8(pos + i)? != _delimiter(i)? then
          return false
        end
      else
        _Unreachable()
        return false
      end
      i = i + 1
    end
    true

  // Check if delimiter (starting at delim_offset) matches at buf_pos
  fun ref _matches_at(
    reader: Reader box,
    buf_pos: USize,
    delim_offset: USize)
    : Bool
  =>
    let delim_len = _delimiter.size() - delim_offset
    if (buf_pos + delim_len) > reader.size() then
      return false
    end
    var i: USize = 0
    while i < delim_len do
      try
        if reader.peek_u8(buf_pos + i)? !=
          _delimiter(delim_offset + i)?
        then
          return false
        end
      else
        _Unreachable()
        return false
      end
      i = i + 1
    end
    true

  // Buffer scanning utilities
  fun ref _find_crlf(
    reader: Reader box,
    from: USize)
    : (USize | None)
  =>
    var i = from
    let limit =
      if reader.size() >= 1 then reader.size() - 1
      else return None
      end
    while i < limit do
      try
        if (reader.peek_u8(i)? == '\r') and
          (reader.peek_u8(i + 1)? == '\n')
        then
          return i
        end
      else
        _Unreachable()
        return None
      end
      i = i + 1
    end
    None

  fun ref _find_byte(
    reader: Reader box,
    byte: U8,
    from: USize,
    to: USize)
    : (USize | None)
  =>
    var i = from
    while i < to do
      try
        if reader.peek_u8(i)? == byte then return i end
      else
        _Unreachable()
        return None
      end
      i = i + 1
    end
    None

  fun ref _is_lwsp(byte: U8): Bool =>
    (byte == ' ') or (byte == '\t')

  fun ref _extract_string(
    reader: Reader box,
    from: USize,
    to: USize)
    : String val
  =>
    let len = to - from
    let s = recover iso String(len) end
    var i = from
    while i < to do
      try s.push(reader.peek_u8(i)?)
      else _Unreachable()
      end
      i = i + 1
    end
    consume s

  fun ref _extract_header_name(
    reader: Reader box,
    from: USize,
    to: USize)
    : String val
  =>
    let len = to - from
    let s = recover iso String(len) end
    var i = from
    while i < to do
      try
        var c = reader.peek_u8(i)?
        if (c >= 'A') and (c <= 'Z') then c = c + 32 end
        s.push(c)
      else
        _Unreachable()
      end
      i = i + 1
    end
    consume s

  fun ref _freeze_headers(): PartHeaders val =>
    let count = _header_accum.size()
    let arr =
      recover iso
        Array[(String val, String val)](count)
      end
    for (k, v) in _header_accum.values() do
      arr.push((k, v))
    end
    PartHeaders(consume arr)

  fun tag _valid_boundary(boundary: String val): Bool =>
    """
    Validate a boundary string per RFC 2046 section 5.1.1.

    Must be 1-70 characters from the set:
    `A-Z a-z 0-9 '()+_,-./:=? ` (space only allowed non-trailing).
    """
    let size = boundary.size()
    if (size == 0) or (size > 70) then
      return false
    end

    var i: USize = 0
    while i < size do
      let c = try boundary(i)? else return false end
      let valid =
        ((c >= 'A') and (c <= 'Z')) or
        ((c >= 'a') and (c <= 'z')) or
        ((c >= '0') and (c <= '9')) or
        (c == '\'') or (c == '(') or (c == ')') or
        (c == '+') or (c == '_') or (c == ',') or
        (c == '-') or (c == '.') or (c == '/') or
        (c == ':') or (c == '=') or (c == '?') or
        (c == ' ')
      if not valid then
        return false
      end
      i = i + 1
    end

    // Trailing space not allowed
    try boundary(size - 1)? != ' ' else false end
