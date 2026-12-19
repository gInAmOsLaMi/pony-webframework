use wl = "web_link"
use "collections"

actor Main
  new create(env: Env) =>
    env.out.print("=== Web Link Parser Demo ===\n")

    // Real GitHub pagination header (as seen in github_rest_api)
    let github_header: String val =
      "<https://api.github.com/repos/octocat/Hello-World/issues?page=2>"
      + "; rel=\"next\", "
      + "<https://api.github.com/repos/octocat/Hello-World/issues?page=5>"
      + "; rel=\"last\", "
      + "<https://api.github.com/repos/octocat/Hello-World/issues?page=1>"
      + "; rel=\"first\", "
      + "<https://api.github.com/repos/octocat/Hello-World/issues?page=1>"
      + "; rel=\"prev\""

    env.out.print("Input header:")
    env.out.print(github_header)
    env.out.print("")

    match wl.ParseLinkHeader(github_header)
    | let links: Array[wl.WebLink val] val =>
      env.out.print("Parsed " + links.size().string() + " links:")
      for link in links.values() do
        env.out.print("  target: " + link.target)
        env.out.print("  rel:    " + link.rel())
        for (k, v) in link.params.pairs() do
          if k != "rel" then
            env.out.print("  " + k + ": " + v)
          end
        end
        env.out.print("")
      end

      // Demonstrate pagination extraction (like github_rest_api does)
      var prev: (String | None) = None
      var next: (String | None) = None
      var first: (String | None) = None
      var last: (String | None) = None

      for link in links.values() do
        match link.rel()
        | "prev" => prev = link.target
        | "next" => next = link.target
        | "first" => first = link.target
        | "last" => last = link.target
        end
      end

      env.out.print("Pagination URLs:")
      let prev_str = match prev | let s: String => s | None => "None" end
      let next_str = match next | let s: String => s | None => "None" end
      let first_str = match first | let s: String => s | None => "None" end
      let last_str = match last | let s: String => s | None => "None" end
      env.out.print("  prev:  " + prev_str)
      env.out.print("  next:  " + next_str)
      env.out.print("  first: " + first_str)
      env.out.print("  last:  " + last_str)

    | let err: wl.InvalidLinkHeader val =>
      env.err.print("Parse error: " + err.string())
    end

    env.out.print("\n=== Additional test cases ===\n")

    // Test valueless parameter
    test_parse("<https://example.com>; rel=\"next\"; myext", env)

    // Test token (unquoted) value
    test_parse("<https://example.com>; rel=next", env)

    // Test multiple space-separated rels
    test_parse("<https://example.com>; rel=\"next prefetch\"", env)

    // Test serialization roundtrip
    let params =
      recover val
        let m = Map[String val, String val]
        m("rel") = "next"
        m("type") = "text/html"
        m("title") = "Page 2"
        m
      end
    let link = wl.WebLink("https://example.com/page/2", params)
    let serialized = link.string()
    env.out.print("Serialized: " + serialized)

    match wl.ParseLinkHeader(serialized)
    | let links: Array[wl.WebLink val] val =>
      try
        if link == links(0)? then
          env.out.print("Roundtrip: OK")
        else
          env.out.print("Roundtrip: FAIL")
        end
      else
        env.out.print("Roundtrip: FAIL (no links)")
      end
    else
      env.out.print("Roundtrip: FAIL (reparse error)")
    end

  fun test_parse(input: String, env: Env) =>
    env.out.print("Input:  " + input)
    match wl.ParseLinkHeader(input)
    | let links: Array[wl.WebLink val] val =>
      for link in links.values() do
        env.out.print("  target: " + link.target + " rel: " + link.rel())
      end
    | let err: wl.InvalidLinkHeader val =>
      env.out.print("  ERROR: " + err.string())
    end
    env.out.print("")