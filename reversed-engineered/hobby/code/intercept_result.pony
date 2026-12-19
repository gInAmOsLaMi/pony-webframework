use stallion = "stallion"

primitive InterceptPass
  """
  Returned by a request interceptor to let the request through to the handler.
  """

class ref InterceptRespond
  """
  Returned by a request interceptor to short-circuit with an HTTP response.
  The handler is never created. Use for auth rejections, rate limits,
  cached responses, redirects, etc.

  Build the response with `set_header()` and `add_header()`, then return
  it from the interceptor.
  """
  let _status: stallion.Status
  let _body: ByteSeq
  embed _headers: Array[(String, String)]

  new ref create(status: stallion.Status, body: ByteSeq) =>
    _status = status
    _body = body
    _headers = Array[(String, String)]

  fun ref set_header(name: String, value: String) =>
    """
    Set a response header, replacing any existing entry with the same
    name. The name is lowercased for HTTP case-insensitivity.
    """
    let lower: String val = name.lower()
    var i: USize = 0
    while i < _headers.size() do
      try
        if _headers(i)?._1 == lower then
          try _headers.delete(i)? end
        else
          i = i + 1
        end
      else
        _Unreachable()
      end
    end
    _headers.push((lower, value))

  fun ref add_header(name: String, value: String) =>
    """
    Add a header without removing existing entries. Use for multi-value
    headers like Set-Cookie. The name is lowercased.
    """
    let lower: String val = name.lower()
    _headers.push((lower, value))

  fun box _response_status(): stallion.Status => _status
  fun box _response_body(): ByteSeq => _body
  fun box _headers_size(): USize => _headers.size()
  fun box _header_at(i: USize): (String, String) ? => _headers(i)?

type InterceptResult is (InterceptPass | InterceptRespond)
  """
  The return type of `RequestInterceptor.apply`. Forces an explicit decision:
  the compiler won't accept an interceptor that forgets to choose.
  """