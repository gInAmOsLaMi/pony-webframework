// Errors that can occur during WebSocket HTTP upgrade handshake validation.
//
// Each error maps to a specific HTTP response:
//   HandshakeRequestTooLarge  -> 400 Bad Request (or 431 if you prefer)
//   HandshakeInvalidHTTP      -> 400 Bad Request
//   HandshakeMissingHost      -> 400 Bad Request
//   HandshakeMissingUpgrade   -> 400 Bad Request
//   HandshakeWrongVersion     -> 426 Upgrade Required (with Sec-WebSocket-Version: 13)
//   HandshakeMissingKey       -> 400 Bad Request
//   HandshakeInvalidKey       -> 400 Bad Request
//   HandshakeAcceptKeyFailed  -> 500 Internal Server Error (server-side SHA-1 failure)

type HandshakeError is
  ( HandshakeRequestTooLarge
  | HandshakeInvalidHTTP
  | HandshakeMissingHost
  | HandshakeMissingUpgrade
  | HandshakeWrongVersion
  | HandshakeMissingKey
  | HandshakeInvalidKey
  | HandshakeAcceptKeyFailed )

primitive HandshakeRequestTooLarge is Stringable
  """
  The HTTP upgrade request exceeded the maximum allowed size.
  """
  fun string(): String => "Handshake request too large"

primitive HandshakeInvalidHTTP is Stringable
  """
  The HTTP request line was malformed or not a GET request.
  """
  fun string(): String => "Invalid HTTP request"

primitive HandshakeMissingHost is Stringable
  """
  The required Host header was missing.
  """
  fun string(): String => "Missing Host header"

primitive HandshakeMissingUpgrade is Stringable
  """
  The required Upgrade and Connection headers were missing or had
  incorrect values.
  """
  fun string(): String => "Missing or invalid Upgrade/Connection headers"

primitive HandshakeWrongVersion is Stringable
  """
  The Sec-WebSocket-Version header was not 13.
  """
  fun string(): String => "Wrong WebSocket version (expected 13)"

primitive HandshakeMissingKey is Stringable
  """
  The Sec-WebSocket-Key header was missing.
  """
  fun string(): String => "Missing Sec-WebSocket-Key header"

primitive HandshakeInvalidKey is Stringable
  """
  The Sec-WebSocket-Key header was not a valid base64-encoded 16-byte value.
  """
  fun string(): String =>
    "Invalid Sec-WebSocket-Key (must be base64-encoded 16 bytes)"

primitive HandshakeAcceptKeyFailed is Stringable
  """
  The Sec-WebSocket-Accept value could not be computed.

  The request was well formed; the SHA-1 hash the accept value is built from
  could not be taken. A server that reports this answers 500 rather than
  400, because nothing about the client's request was wrong.
  """
  fun string(): String => "Could not compute Sec-WebSocket-Accept"