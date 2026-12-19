primitive ParseCookies
  """
  Parse the Cookie request header (RFC 6265 §5.4).
  
  The Cookie header contains semicolon-separated name-value pairs:
  `name1=value1; name2=value2; ...`. This parser extracts those pairs and
  creates a `RequestCookies` collection.
  
  Parsing is lenient per RFC 6265 §5.4: whitespace around names and values
  is stripped, and pairs without a `=` are stored with an empty value.
  """
  fun from_headers(headers: Headers val): RequestCookies val =>
    """
    Parse cookies from the Cookie header(s) in the given headers.
    
    Multiple Cookie headers are treated as a single cookie list (the values
    are combined). Returns an empty collection if no Cookie header is present.
    """
    let cookies = recover iso RequestCookies end
    match headers.get("cookie")
    | let cookie_header: String val =>
      for pair in cookie_header.split(";").values() do
        let trimmed = OWS.trim(pair)
        if trimmed.size() > 0 then
          try
            let eq_pos = trimmed.find("=")?
            let name = OWS.trim(trimmed.trim(0, eq_pos.usize()))
            let value = OWS.trim(trimmed.trim(eq_pos.usize() + 1))
            if name.size() > 0 then
              cookies.add(RequestCookie(name, value))
            end
          else
            // Pair without '=' — store with empty value
            if trimmed.size() > 0 then
              cookies.add(RequestCookie(trimmed, ""))
            end
          end
        end
      end
    end
    consume cookies