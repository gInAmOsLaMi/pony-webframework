class val RequestCookie
  """
  A single cookie from the Cookie request header.
  
  Cookies are name-value pairs separated by `;` (RFC 6265 §5.4). The name
  and value are stored as-is from the header (no decoding is performed).
  """
  let name: String val
  let value: String val

  new val create(name': String val, value': String val) =>
    """
    Create a cookie with the given name and value.
    """
    name = name'
    value = value'