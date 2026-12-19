class _FragmentReassembler
  """
  Reassembles fragmented WebSocket messages.

  Buffers continuation frames until the final fragment arrives, enforces
  `max_message_size`, and validates UTF-8 for text messages. Control
  frames (ping, pong, close) bypass this class entirely — the caller
  dispatches them before reaching the reassembler.

  Bug-prevention notes:
  - Rejects a continuation frame (opcode 0x00) without a preceding start
    frame (text or binary). This prevents orphaned continuations from
    corrupting state.
  - Rejects a new start frame (text or binary) while a fragmented message
    is in progress. This prevents interleaved messages from corrupting
    the reassembly buffer.
  - Enforces `max_message_size` incrementally as fragments arrive, not
    just at the end. This prevents OOM from a malicious client sending
    many small fragments that together exceed the limit.
  - Validates UTF-8 only on the final reassembled message, not on each
    fragment. This is correct because a multi-byte UTF-8 character can
    span fragment boundaries.
  - Resets state after each message (complete or error) to prevent
    state leakage between messages.
  """
  var _in_progress: Bool = false
  var _is_text: Bool = false
  var _buf: Array[U8] ref = Array[U8]
  var _total_size: USize = 0

  fun ref frame(
    fin: Bool,
    opcode: U8,
    payload: Array[U8] val,
    max_size: USize)
    : (_CompleteMessage | _FragmentContinue | _ReassemblyError)
  =>
    """
    Process a data frame (text, binary, or continuation).

    Returns `_CompleteMessage` when the full message is assembled,
    `_FragmentContinue` when more fragments are expected, or
    `_ReassemblyError` on protocol violation.
    """
    if opcode == 0x00 then
      // Continuation frame
      if not _in_progress then
        return _ReassemblyError(CloseProtocolError)
      end
    else
      // Text (0x01) or binary (0x02) — starts a new message
      if _in_progress then
        return _ReassemblyError(CloseProtocolError)
      end
      _in_progress = true
      _is_text = (opcode == 0x01)
      _buf = Array[U8]
      _total_size = 0
    end

    // Accumulate payload and check size limit
    _total_size = _total_size + payload.size()
    if _total_size > max_size then
      _reset()
      return _ReassemblyError(CloseMessageTooBig)
    end
    _buf.append(payload)

    if fin then
      // Message complete. Build val array from buffer.
      let is_text' = _is_text
      let msg_s = String(_buf.size())
      for b in _buf.values() do
        msg_s.push(b)
      end
      let message_data: Array[U8] val = msg_s.clone().iso_array()
      _reset()

      // Validate UTF-8 for text messages (only on complete message, not
      // on each fragment, because multi-byte characters can span fragments)
      if is_text' then
        if not _Utf8Validator.is_valid(message_data) then
          return _ReassemblyError(CloseInvalidPayload)
        end
      end

      _CompleteMessage(is_text', message_data)
    else
      _FragmentContinue
    end

  fun ref _reset() =>
    """
    Reset reassembly state for the next message.
    """
    _in_progress = false
    _is_text = false
    _buf = Array[U8]
    _total_size = 0

class val _CompleteMessage
  """
  A fully reassembled WebSocket message.
  """
  let is_text: Bool
  let data: Array[U8] val

  new val create(is_text': Bool, data': Array[U8] val) =>
    is_text = is_text'
    data = data'

primitive _FragmentContinue
  """
  More fragments are expected to complete the message.
  """

class val _ReassemblyError
  """
  A reassembly error with the close code to send.
  """
  let code: CloseCode

  new val create(code': CloseCode) =>
    code = code'