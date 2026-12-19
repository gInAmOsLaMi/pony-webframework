use wl = "web_link"
use "collections"

actor Main
  new create(env: Env) =>
    env.out.print("=== Upstream Probe Harness ===\n")

    let probes = _make_probes()

    for (name, input) in probes.values() do
      run_probe(name, input, env)
    end

    env.out.print("\n=== Probe Complete ===")

  fun run_probe(name: String, input: String, env: Env) =>
    env.out.print("--- " + name + " ---")
    env.out.print("Input: " + input)
    match wl.ParseLinkHeader(input)
    | let links: Array[wl.WebLink val] val =>
      env.out.print("Result: OK (" + links.size().string() + " link(s))")
      for link in links.values() do
        env.out.print("  target: " + link.target)
        env.out.print("  rel:    " + link.rel())
        for (k, v) in link.params.pairs() do
          if k != "rel" then
            env.out.print("  " + k + ": " + v)
          end
        end
      end
    | let err: wl.InvalidLinkHeader val =>
      env.out.print("Result: InvalidLinkHeader")
    end
    env.out.print("")

  fun _make_probes(): Array[(String, String)] val =>
    recover val
      let arr = Array[(String, String)]
      
      // Quoted vs unquoted rel values
      arr.push(("quoted rel", "<https://example.com>; rel=\"next\""))
      arr.push(("unquoted rel", "<https://example.com>; rel=next"))
      arr.push(("mixed case param name", "<https://example.com>; REL=\"next\""))
      
      // Multiple parameters
      arr.push(("multiple params", "<https://example.com>; rel=\"next\"; type=\"text/html\"; title=\"test\""))
      arr.push(("params with spaces", "<https://example.com> ; rel = \"next\" ; type = \"text/html\" "))
      
      // Malformed angle brackets
      arr.push(("missing opening bracket", "https://example.com>; rel=\"next\""))
      arr.push(("missing closing bracket", "<https://example.com; rel=\"next\""))
      arr.push(("no brackets at all", "https://example.com; rel=\"next\""))
      arr.push(("empty brackets", "<>; rel=\"next\""))
      arr.push(("extra content after", "<https://example.com>; rel=\"next\" garbage"))
      
      // Empty string and whitespace
      arr.push(("empty string", ""))
      arr.push(("whitespace only", "   \t  "))
      arr.push(("newlines", "\n\r\n"))
      
      // Unicode
      arr.push(("unicode in url", "<https://example.com/测试>; rel=\"next\""))
      arr.push(("unicode in rel", "<https://example.com>; rel=\"下一页\""))
      arr.push(("unicode in param", "<https://example.com>; title=\"测试\""))
      
      // Commas inside quoted params
      arr.push(("comma in quoted title", "<https://example.com>; rel=\"next\"; title=\"a,b,c\""))
      arr.push(("semicolon in quoted title", "<https://example.com>; rel=\"next\"; title=\"a;b;c\""))
      arr.push(("equals in quoted title", "<https://example.com>; rel=\"next\"; title=\"a=b\""))
      
      // Duplicate rel
      arr.push(("duplicate rel param", "<https://example.com>; rel=\"first\"; rel=\"second\""))
      arr.push(("duplicate other param", "<https://example.com>; rel=\"next\"; title=\"first\"; title=\"second\""))
      
      // Rel values with commas (RFC 8288 allows extrel lists)
      arr.push(("space-separated rels", "<https://example.com>; rel=\"next prefetch\""))
      arr.push(("multiple space-separated rels", "<https://example.com>; rel=\"next prev last first\""))
      arr.push(("comma in rel value (quoted)", "<https://example.com>; rel=\"next,prev\""))
      
      // CR/LF injection through URL inside <...>
      arr.push(("CR in URL", "<https://example.com\r>; rel=\"next\""))
      arr.push(("LF in URL", "<https://example.com\n>; rel=\"next\""))
      arr.push(("CRLF in URL", "<https://example.com\r\n>; rel=\"next\""))
      arr.push(("CR in param value", "<https://example.com>; rel=\"next\r\""))
      arr.push(("LF in param value", "<https://example.com>; rel=\"next\n\""))
      
      // Missing semicolons
      arr.push(("missing semicolon before param", "<https://example.com> rel=\"next\""))
      arr.push(("missing semicolon between params", "<https://example.com>; rel=\"next\" type=\"text/html\""))
      
      // Very large headers
      arr.push(("many links", _make_many_links(100)))
      arr.push(("long URL", _make_long_url()))
      arr.push(("many params", _make_many_params(50)))
      
      // Percent encoded URLs
      arr.push(("percent encoded URL", "<https://example.com/path%20with%20spaces>; rel=\"next\""))
      arr.push(("percent encoded param", "<https://example.com>; title=\"hello%20world\""))
      
      // Edge cases
      arr.push(("valueless param", "<https://example.com>; rel=\"next\"; myext"))
      arr.push(("valueless param multiple", "<https://example.com>; rel=\"next\"; ext1; ext2"))
      arr.push(("unterminated URI", "<https://example.com"))
      arr.push(("unterminated quote", "<https://example.com>; rel=\"next"))
      arr.push(("backslash escape quote", "<https://example.com>; title=\"say \\\"hello\\\"\""))
      arr.push(("backslash escape backslash", "<https://example.com>; title=\"path\\\\to\\\\file\""))
      arr.push(("backslash at end of quoted", "<https://example.com>; title=\"test\\\""))
      arr.push(("empty quoted string", "<https://example.com>; rel=\"next\"; title=\"\""))
      arr.push(("token value with special chars", "<https://example.com>; rel=next; type=text/html"))
      arr.push(("multiple comma links", "<https://a.com>; rel=\"first\", <https://b.com>; rel=\"last\""))
      arr.push(("leading comma", ", <https://example.com>; rel=\"next\""))
      arr.push(("trailing comma", "<https://example.com>; rel=\"next\", "))
      arr.push(("consecutive commas", ",, <https://example.com>; rel=\"next\",,"))
      arr.push(("only comma", ","))
      arr.push(("single char URI", "<x>; rel=\"next\""))
      arr.push(("URI with fragment", "<https://example.com#section>; rel=\"next\""))
      arr.push(("URI with query", "<https://example.com?foo=bar&baz=qux>; rel=\"next\""))
      arr.push(("relative URI", "</relative/path>; rel=\"next\""))
      arr.push(("URN", "<urn:example:resource>; rel=\"next\""))
      arr.push(("data URI", "<data:text/plain,hello>; rel=\"next\""))
      arr.push(("param name with underscore", "<https://example.com>; rel=\"next\"; my_param=\"value\""))
      arr.push(("param name with hyphen", "<https://example.com>; rel=\"next\"; my-param=\"value\""))
      arr.push(("param name with star (RFC 8187)", "<https://example.com>; title*=\"utf-8''hello\""))
      
      consume arr
    end

  fun _make_many_links(count: USize): String =>
    recover val
      let result = String
      var i: USize = 0
      while i < count do
        if i > 0 then result.append(", ") end
        result.append("<https://example.com/page/")
        result.append(i.string())
        result.append(">; rel=\"next\"")
        i = i + 1
      end
      result
    end

  fun _make_long_url(): String =>
    recover val
      let result = String
      result.append("<https://example.com/")
      var i: USize = 0
      while i < 10000 do
        result.push('a')
        i = i + 1
      end
      result.append(">; rel=\"next\"")
      result
    end

  fun _make_many_params(count: USize): String =>
    recover val
      let result = String
      result.append("<https://example.com>; rel=\"next\"")
      var i: USize = 0
      while i < count do
        result.append("; param")
        result.append(i.string())
        result.append("=\"value")
        result.append(i.string())
        result.append("\"")
        i = i + 1
      end
      result
    end