// WebSocket close status codes defined in RFC 6455 Section 7.4.1.
//
// These are the codes that can be SENT by the server (CloseCode type).
// The CloseStatus type (in close_status.pony) is a superset that adds
// indicator codes (1005, 1006) and OtherCloseCode for received codes.

type CloseCode is
  ( CloseNormal
  | CloseGoingAway
  | CloseProtocolError
  | CloseUnsupportedData
  | CloseInvalidPayload
  | ClosePolicyViolation
  | CloseMessageTooBig
  | CloseInternalError )

primitive CloseNormal is Stringable
  """
  Normal closure (1000). The connection fulfilled its purpose.
  """
  fun code(): U16 => 1000
  fun string(): String => "1000 Normal Closure"

primitive CloseGoingAway is Stringable
  """
  Going away (1001). The endpoint is shutting down.
  """
  fun code(): U16 => 1001
  fun string(): String => "1001 Going Away"

primitive CloseProtocolError is Stringable
  """
  Protocol error (1002). A protocol violation was detected.
  """
  fun code(): U16 => 1002
  fun string(): String => "1002 Protocol Error"

primitive CloseUnsupportedData is Stringable
  """
  Unsupported data (1003). An unsupported data type was received.
  """
  fun code(): U16 => 1003
  fun string(): String => "1003 Unsupported Data"

primitive CloseInvalidPayload is Stringable
  """
  Invalid payload (1007). A message payload was not valid.
  """
  fun code(): U16 => 1007
  fun string(): String => "1007 Invalid Payload"

primitive ClosePolicyViolation is Stringable
  """
  Policy violation (1008). A policy was violated.
  """
  fun code(): U16 => 1008
  fun string(): String => "1008 Policy Violation"

primitive CloseMessageTooBig is Stringable
  """
  Message too big (1009). A message exceeded the size limit.
  """
  fun code(): U16 => 1009
  fun string(): String => "1009 Message Too Big"

primitive CloseInternalError is Stringable
  """
  Internal error (1011). An unexpected server error occurred.
  """
  fun code(): U16 => 1011
  fun string(): String => "1011 Internal Error"