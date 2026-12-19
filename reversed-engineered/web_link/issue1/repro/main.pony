use "web_link"

actor Main
  new create(env: Env) =>
    let cases: Array[String val] val = recover val
      [
        "<https://example.com\r>; rel=\"next\""
        "<https://example.com>; rel=\"next\n\""
        "<https://example.com>; rel=\"next\""
      ]
    end
    for raw in cases.values() do
      match ParseLinkHeader(raw)
      | let links: Array[WebLink val] val =>
        var line = "ACCEPTED (" + links.size().string()
          + " link) rel=["
        let rel = try links(0)?.rel() else "" end
        for b in rel.values() do
          if b < ' ' then
            line = line + "<CTL " + b.i64().string() + "> "
          else
            line = line + b.string()
          end
        end
        env.out.print(line + "]")
      | let err: InvalidLinkHeader val =>
        env.out.print("REJECTED")
      end
    end
