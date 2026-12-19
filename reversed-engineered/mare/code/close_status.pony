// CloseStatus covers all close status codes that can be reported to the
// application via the on_closed() callback. This is a superset of CloseCode
// (the send API type) — it adds indicator codes (1005, 1006) and
// OtherCloseCode for valid codes without named primitives.
//
// Bug-prevention note: 1005 (No Status Received) and 1006 (Abnormal Closure)
// are indicator codes that must NEVER appear on the wire. Separating them
// from CloseCode (which is the send API type) makes this structural: you
// cannot accidentally construct a frame with CloseNoStatusReceived because
// CloseNoStatusReceived is not a member of CloseCode.

type CloseStatus is
  ( CloseCode
  | CloseNoStatusReceived
  | CloseAbnormalClosure
  | OtherCloseCode )

primitive CloseNoStatusReceived is Stringable
  """
  No status received (1005).

  Indicates the close frame had no payload. This is an indicator code that
  must never appear on the wire — it exists only for the application callback.
  """
  fun code(): U16 => 1005
  fun string(): String => "1005 No Status Received"

primitive CloseAbnormalClosure is Stringable
  """
  Abnormal closure (1006).

  Indicates the TCP connection dropped without a close handshake. This is an
  indicator code that must never appear on the wire — it exists only for the
  application callback.
  """
  fun code(): U16 => 1006
  fun string(): String => "1006 Abnormal Closure"

class val OtherCloseCode is Stringable
  """
  A valid close status code without a named primitive.

  Covers application-defined codes (3000-4999), IANA-registered codes without
  named primitives (1010, 1012-1014), and any future additions. The raw code
  is preserved for application inspection.
  """
  let _code: U16

  new val create(code': U16) =>
    _code = code'

  fun code(): U16 => _code

  fun string(): String =>
    _code.string() + " Other"