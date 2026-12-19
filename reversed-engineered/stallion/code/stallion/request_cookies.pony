class val RequestCookies
  """
  A collection of cookies parsed from the Cookie request header.
  
  Cookies are stored in insertion order. Use `get()` to retrieve a cookie
  by name (case-sensitive), or `values()` to iterate over all cookies.
  """
  embed _cookies: Array[RequestCookie val]

  new create() =>
    """
    Create an empty cookie collection.
    """
    _cookies = Array[RequestCookie val]

  fun ref add(cookie: RequestCookie val) =>
    """
    Add a cookie to the collection.
    """
    _cookies.push(cookie)

  fun get(name: String): (String val | None) =>
    """
    Get the value for the given cookie name (case-sensitive).
    
    Returns `None` if no cookie with that name exists.
    """
    for cookie in _cookies.values() do
      if cookie.name == name then
        return cookie.value
      end
    end
    None

  fun size(): USize =>
    """
    Return the number of cookies.
    """
    _cookies.size()

  fun values(): ArrayValues[RequestCookie val, this->Array[RequestCookie val]] =>
    """
    Iterate over all cookies.
    """
    _cookies.values()