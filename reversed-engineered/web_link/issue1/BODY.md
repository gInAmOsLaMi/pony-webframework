## Description

`ParseLinkHeader` accepts raw control characters — including CR (`\r`) and LF (`\n`) — inside both URI references (`<...>`) and quoted parameter values. RFC 7230 excludes CTLs from `field-content`, and its `quoted-string` grammar (`qdtext`) excludes them as well; a parser for RFC 8288 `Link` values should reject such input rather than return it as parsed data.

## Affected versions

- Affected: main (5a70568) and all released versions (the scanning loops have always accepted any byte up to the terminator)
- Affected release: unreleased as of this report
- Tested with: ponyc 0.78.2, Linux x86-64

## Steps to reproduce

Build the repro against a clone of this repo (`ponyc -p <web_link-clone> -o /tmp/wlprobe repro`) and run. Actual output is shown in each block.

```pony
use "web_link"

actor Main
  new create(env: Env) =>
    let cases: Array[String val] val = recover val
      [
        "<https://example.com\r>; rel=\"next\""
        "<https://example.com>; rel=\"next\n\""
      ]
    end
    for raw in cases.values() do
      match ParseLinkHeader(raw)
      | let links: Array[WebLink val] val =>
        env.out.print("ACCEPTED: " + links.size().string()
          + " link(s); rel=[" + links(0)?.rel() + "]")
      | let err: InvalidLinkHeader val =>
        env.out.print("REJECTED")
      end
    end
```

Actual:

```
ACCEPTED (1 link) rel=[next]
ACCEPTED (1 link) rel=[next<CTL 10>]
ACCEPTED (1 link) rel=[next]
```

(Captured from `repro/main.pony`, which marks CTL bytes in the parsed
value; the CR-in-URI case shows the same acceptance through
`WebLink.target`.)

## Expected vs actual behavior

RFC 7230 §3.2 defines `field-content` without CTLs, and `quoted-string` allows only `qdtext` = HTAB / SP / %x21 / %x23-5B / %x5D-7E / obs-text. A `Link` header carrying raw CR or LF inside a URI reference or a quoted parameter is malformed, and RFC 8288 parsing should say so.

- Expected: `InvalidLinkHeader`
- Actual: the header parses; the CR/LF survives in `WebLink.target` / parameter values

## Impact

Parsing happens on data received from the network (for example the pagination `Link` headers consumed by `github_rest_api`'s `_extract_pagination_links`). A malicious or compromised server can embed CR/LF in link values. Code that re-serializes parsed links into a header line (proxies, caches, test doubles, follow-up request builders other than the guarded ones) gets an injection vector. The current `github_rest_api` request actors independently reject control characters in URLs, which limits exposure for that one consumer, but the parser itself is lenient.

## Possible fix direction

Reject CTLs (`%x00-%x1F` plus DEL) while scanning the URI reference in `_parse_uri_reference` and inside `_parse_quoted_string` — the same posture already taken for request URLs. Roughly: in both loops, treat a byte `< ' '` (except that OWS handling elsewhere already consumes spaces/htab structurally) as invalid rather than content.

## What I've seen this tool do

I use this library to parse RFC 8288 `Link` headers for API pagination. Reproduced with the repro above and with `parse_link_header` directly; the tchar and escape-handling paths are otherwise correct (I verified `\"`/`\\` escapes and `title*` extended parameters parse fine).
