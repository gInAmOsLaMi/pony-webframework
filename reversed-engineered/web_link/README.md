# Web Link Parser (RFC 8288)

A Pony implementation of an RFC 8288 HTTP Link header parser. This package parses `Link:` response headers (e.g., `<url>; rel="next"`) into structured `WebLink` objects.

## What This Package Is

A **parser only**. It takes a raw Link header string and returns either:
- `Array[WebLink val] val` — successfully parsed links
- `InvalidLinkHeader val` — parse error

## What This Package Is NOT

| Not | Where That Lives |
|-----|------------------|
| An HTTP client | `stdlib/http_client` (what `github_rest_api` uses for requests) |
| A redirect handler | Application layer |
| TLS/SSL handling | `stdlib/net/ssl` |
| A full HTTP response parser | `stdlib/http` |

The `github_rest_api` package uses `stdlib/http_client` for the request layer, then passes the `Link` response header string to `web_link.ParseLinkHeader` for pagination link extraction (see `github_rest_api/_extract_pagination_links.pony`).

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    ParseLinkHeader (primitive)              │
│                    Entry point — applies raw string         │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                    _LinkParser (class ref)                  │
│         Hand-rolled recursive descent parser                │
│   Grammar per RFC 8288 / RFC 7230:                          │
│     Link       = #link-value                                │
│     link-value = "<" URI-Reference ">" *( OWS ";" OWS       │
│                  link-param )                               │
│     link-param = token BWS [ "=" BWS ( token /              │
│                  quoted-string ) ]                          │
└──────────────────────────┬──────────────────────────────────┘
                           │
           ┌───────────────┼───────────────┐
           ▼               ▼               ▼
    ┌─────────────┐ ┌─────────────┐ ┌─────────────┐
    │  WebLink    │ │   Invalid   │ │  _Unreachable│
    │  (class val)│ │ LinkHeader  │ │ (primitive) │
    └─────────────┘ └─────────────┘ └─────────────┘
```

### Key Types

- **`WebLink`** (`val`, `Stringable`, `Equatable`): A parsed link with:
  - `target: String val` — the URI-Reference from inside `<...>`
  - `params: Map[String val, String val] val` — all parameters (lowercased keys)
  - `rel(): String val` — convenience accessor for `rel` param (empty if absent)
  - `param(name: String): (String val \| None)` — lookup any parameter
  - `string(): String` — serialize back to link-value format (rel first, others sorted)

- **`ParseLinkHeader`** (primitive): Entry point. `apply(raw: String val): (Array[WebLink val] val \| InvalidLinkHeader val)`

- **`InvalidLinkHeader`** (primitive, `Stringable`): Parse error. `string()` returns `"InvalidLinkHeader"`.

- **`_Unreachable`** (primitive): Panic handler for code paths that should be impossible (e.g., `try`/`else` branches where prior checks guarantee success). Prints file:line and exits.

## Parsing Rules (What It Accepts/Rejects)

### Accepted

| Input | Behavior |
|-------|----------|
| `<https://example.com>; rel="next"` | Standard quoted rel |
| `<https://example.com>; rel=next` | Unquoted token rel |
| `<https://example.com>; REL="next"` | Case-insensitive param names (lowercased) |
| `<https://example.com>; rel="next"; type="text/html"` | Multiple params |
| `<https://example.com> ; rel = "next"` | Extra whitespace (OWS/BWS) |
| `<https://example.com>; rel="next prefetch"` | Space-separated rel values (RFC 8288 extrel) |
| `<https://example.com>; rel="next"; myext` | Valueless params → empty string |
| `<https://example.com/a,b,c>; rel="next"` | Commas inside `<...>` are part of URI |
| `, <https://example.com>; rel="next"` | Leading/consecutive/trailing commas skipped (RFC 7230) |
| `<https://example.com/测试>; rel="next"` | Unicode in URI/params |
| `<https://example.com>; title="a;b=c"` | Semicolons, equals, commas in quoted values |
| `<https://example.com>; rel="first"; rel="second"` | Duplicate params — **first wins** |
| Empty string / whitespace only | Returns empty array (not error) |

### Rejected (Returns `InvalidLinkHeader`)

| Input | Reason |
|-------|--------|
| `https://example.com; rel="next"` | Missing `<` `>` around URI |
| `<https://example.com` | Unterminated URI reference |
| `<https://example.com>; rel="next` | Unterminated quoted string |
| `<https://example.com> rel="next"` | Missing `;` before param |
| `<https://example.com>; rel="next" type="text/html"` | Missing `;` between params |
| `<https://example.com>; title="text/html"` | Missing required `rel` parameter |
| `<https://example.com>; title="say \"hello\""` | Backslash escapes in quoted strings **not supported** |
| `<https://example.com>; title*="utf-8''hello"` | `*` not a valid token char (RFC 8187 not supported) |
| `<https://example.com>; rel=text/html` | `/` not a token char — use quotes |
| `<>; rel="next"` | **Accepted** but target is empty string (see bug below) |

## Known Limitations (Documented Upstream)

1. **Multiple `hreflang` values**: RFC 8288 allows repeated `hreflang` params; only first occurrence is kept.
2. **RFC 8187 extended parameters**: `title*`, `rel*` etc. — raw value stored as-is, no decoding.
3. **Backslash escapes in quoted strings**: Not implemented. Input like `title="say \"hello\""` is rejected.
4. **Empty URI reference**: `<>; rel="next"` is accepted with empty `target` (arguably a bug — RFC 8288 requires URI-Reference).

## CR/LF Injection Vulnerability (Upstream)

**The parser accepts raw CR (`\r`) and LF (`\n`) characters inside `<...>` URI references and quoted parameter values.** This is a potential header injection vector if the parsed output is re-serialized into an HTTP header without sanitization.

| Input | Upstream Result |
|-------|-----------------|
| `<https://example.com\r>; rel="next"` | **Accepted** — CR preserved in target |
| `<https://example.com\n>; rel="next"` | **Accepted** — LF preserved in target |
| `<https://example.com>; rel="next\r"` | **Accepted** — CR preserved in rel value |

This behavior matches the upstream package exactly. Consumers should sanitize or validate targets/params before reuse in HTTP contexts.

## Usage

```pony
use wl = "web_link"

match wl.ParseLinkHeader(link_header)
| let links: Array[wl.WebLink val] val =>
  for link in links.values() do
    env.out.print(link.target + " rel=" + link.rel())
    // Access other params: link.param("type")?
  end
| wl.InvalidLinkHeader =>
  env.err.print("Malformed Link header")
end
```

### Pagination Example (github_rest_api style)

```pony
primitive ExtractPagination
  fun apply(header: String): ((String \| None), (String \| None)) =>
    match wl.ParseLinkHeader(header)
    | let links: Array[wl.WebLink val] val =>
      var prev: (String \| None) = None
      var next: (String \| None) = None
      for link in links.values() do
        match link.rel()
        | "prev" => prev = link.target
        | "next" => next = link.target
        end
      end
      (prev, next)
    | wl.InvalidLinkHeader => (None, None)
    end
```

## Building and Testing

```bash
# Build library + tests
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/wl web_link

# Run tests (28 tests: 5 property + 23 example-based)
/tmp/wl/web_link

# Build demo
ponyc -Dopenssl_3.0.x --debug --thin-lto -p /path/to/web_link -o /tmp/demo demo
/tmp/demo/demo
```

## Files

| File | Purpose |
|------|---------|
| `web_link.pony` | Public API: `WebLink`, package docstring |
| `parse_link_header.pony` | `ParseLinkHeader` primitive entry point |
| `_link_parser.pony` | Recursive descent parser implementation |
| `invalid_link_header.pony` | Error type |
| `_unreachable.pony` | Panic primitive for impossible paths |
| `_test.pony` | Test registration (actor `Main is TestList`) |
| `_test_parse_link_header.pony` | All 28 tests (property + example-based) |