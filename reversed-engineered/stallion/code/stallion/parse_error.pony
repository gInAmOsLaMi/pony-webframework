primitive TooLarge
  """
  Request line or headers exceed the configured size limit.
  """
  fun string(): String => "TooLarge"

primitive UnknownMethod
  """
  HTTP method string not recognized.
  """
  fun string(): String => "UnknownMethod"

primitive InvalidURI
  """
  Request URI is invalid.
  """
  fun string(): String => "InvalidURI"

primitive InvalidVersion
  """
  HTTP version is not HTTP/1.0 or HTTP/1.1.
  """
  fun string(): String => "InvalidVersion"

primitive BareCRLF
  """
  A bare CR or bare LF appears inside a protocol line.
  
  Only CRLF terminates a line. This is the request-smuggling vector we close:
  an intermediary that splits on a bare CR/LF would see a message boundary where
  we don't, desynchronizing the two.
  """
  fun string(): String => "BareCRLF"

primitive InvalidFieldName
  """
  A header or trailer field name is not a valid token.
  """
  fun string(): String => "InvalidFieldName"

primitive InvalidFieldValue
  """
  A header or trailer field value contains a forbidden byte (NUL).
  """
  fun string(): String => "InvalidFieldValue"

primitive ObsFold
  """
  A header or trailer field uses obsolete line folding.
  """
  fun string(): String => "ObsFold"

primitive InvalidRequestLine
  """
  The request line is not `method SP request-target SP HTTP-version CRLF`.
  """
  fun string(): String => "InvalidRequestLine"

primitive InvalidContentLength
  """
  Content-Length is non-numeric, negative, or has conflicting values.
  """
  fun string(): String => "InvalidContentLength"

primitive InvalidChunk
  """
  A chunk-size line is malformed.
  """
  fun string(): String => "InvalidChunk"

primitive InvalidChunkExtension
  """
  A chunk extension contains forbidden or malformed bytes.
  """
  fun string(): String => "InvalidChunkExtension"

primitive BodyTooLarge
  """
  Request body exceeds the configured maximum body size.
  """
  fun string(): String => "BodyTooLarge"

primitive InvalidTransferEncoding
  """
  Transfer-Encoding is syntactically valid but cannot frame the message.
  """
  fun string(): String => "InvalidTransferEncoding"

primitive UnsupportedTransferEncoding
  """
  Transfer-Encoding names a transfer coding the server does not implement.
  """
  fun string(): String => "UnsupportedTransferEncoding"

primitive ContentLengthWithTransferEncoding
  """
  A request carries both Content-Length and Transfer-Encoding.
  
  RFC 9112 §6.3 forbids this combination because it's a request-smuggling vector:
  an intermediary that honors one header while we honor the other can be
  desynchronized, letting a smuggled request slip past.
  """
  fun string(): String => "ContentLengthWithTransferEncoding"

primitive ForbiddenTrailer
  """
  A trailer field carries a name that is not allowed in a trailer section.
  
  RFC 9110 §6.5.1 forbids trailer fields that affect message framing, routing,
  request modifiers, authentication, or payload processing.
  """
  fun string(): String => "ForbiddenTrailer"

primitive BadHostHeader
  """
  A request's Host header field is missing (HTTP/1.1) or duplicated (any version).
  
  A second Host line is request-smuggling surface regardless of version.
  """
  fun string(): String => "BadHostHeader"

primitive InvalidHostValue
  """
  A request's Host header field value is not a well-formed host.
  """
  fun string(): String => "InvalidHostValue"

primitive MismatchedHost
  """
  A request's Host header field value disagrees with the request-target authority.
  
  A request that presents two disagreeing host identities is a routing-confusion /
  request-smuggling vector ("Host of Troubles").
  """
  fun string(): String => "MismatchedHost"

primitive MissingConnectPort
  """
  A CONNECT request-target lacks the required port.
  
  RFC 9112 §3.2 defines `authority-form = uri-host ":" port`.
  """
  fun string(): String => "MissingConnectPort"

primitive UserinfoInTarget
  """
  A request-target authority carries a userinfo subcomponent.
  
  RFC 9110 §4.2.4 deprecates userinfo in http/https URIs: a client MUST NOT
  send it, and a recipient should treat its presence as an error.
  """
  fun string(): String => "UserinfoInTarget"

type ParseError is
  ( TooLarge | UnknownMethod | InvalidURI | InvalidVersion
  | BareCRLF | InvalidFieldName | InvalidFieldValue | ObsFold
  | InvalidRequestLine | InvalidContentLength | InvalidChunk
  | InvalidChunkExtension | BodyTooLarge
  | InvalidTransferEncoding
  | UnsupportedTransferEncoding
  | ContentLengthWithTransferEncoding
  | ForbiddenTrailer | BadHostHeader | InvalidHostValue
  | MismatchedHost | MissingConnectPort
  | UserinfoInTarget )
  """
  Parse error encountered during HTTP request parsing.
  """