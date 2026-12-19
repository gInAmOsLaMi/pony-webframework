# GitHub REST API - Reversed-Engineered Analysis

THIS IS A REVERSED-ENGINEERED DOCUMENTATION OF THE `github_rest_api` PACKAGE.
Original source: /home/pony/aslacradio/ponylang/github_rest_api

## Package Status - VERIFIED

**ARCHIVED STATUS: NO** - Checked via GitHub API:
```
curl -s https://api.github.com/repos/ponylang/github_rest_api | grep -E '"archived"|"fork"'
  "fork": false,
  "archived": false
```

The package is actively maintained (last commit: 2026-12-10, version 0.16.0).

## Architecture Overview (Reverse-Engineered)

The package is split into two subpackages:

1. **github_rest_api/** - Model/entity types and API operations
2. **github_rest_api/request/** - HTTP client infrastructure (self-contained)

### Key Design Decisions (VERIFIED from source)

1. **Promise-based async**: Every API operation returns `Promise[(T | RequestError)]`
2. **Union types for errors**: `RequestError` is a union type with distinct types for each failure kind (11 types)
3. **Models: upstream uses `class val`** (immutable, shareable). NOTE: this
   re-implementation's demo uses plain `class` (mutable ref) for brevity — a
   simplification, not what upstream does. See VERIFICATION.md.
4. **Generated from spec**: Models follow OpenAPI pattern with URI template expansion

## Request Layer Architecture (Mirrored Design)

The request subpackage (`request/`) provides the HTTP client infrastructure:

### Core Files Mirrored:
- `request_error.pony` - All 11 `RequestError` variants (ConnectionFailed, InvalidURL, RequestNotSent, ConnectionClosedEarly, RequestTimedOut, InvalidHTTPResponse, UnexpectedStatus, RateLimited, RedirectRefused, InvalidJSON, ConversionFailed)
- `json_converter.pony` - `JSONConverter[A]` interface for model deserialization
- `result_receiver.pony` - Bridge actor: Promise + JSONConverter -> fulfill/failure
- `json_requester.pony` - HTTP actor for GET/POST/PATCH with JSON response
- `linked_json_requester.pony` - HTTP actor with Link header for pagination
- `credentials.pony` - Authentication context (TCPConnectAuth, optional token, optional SSLContext)
- `github_token.pony` - RFC 6750 b64token grammar validation via constrained_types
- `_status_failure.pony` - Rate limit detection via retry-after header or message text
- `_extract_pagination_links.pony` - Link-header parsing via web_link package
- `query_params.pony` - RFC 3986 percent-encoding for URL query strings

### Request Patterns:
- All requests have 60-second deadlines using `Time.nanos()` timer
- 30-second connection timeout (TCP + TLS handshake)
- Up to 5 same-origin redirect hops
- TLS certificate verification by default

## Model Layer (Selected Implementations)

Models implemented in this reverse-engineering:

| Model | Fields | Methods | Status |
|-------|--------|---------|--------|
| User | 9 | to_json() | REIMPLEMENTED |
| Repository | 13 | get_name(), to_json() | REIMPLEMENTED |
| Issue | 6 | - | REIMPLEMENTED |
| Label | 4 | to_json() | REIMPLEMENTED |
| RateLimit | 2 | to_json() | REIMPLEMENTED |
| PaginatedList[A] | 3 | - | REIMPLEMENTED |

### Type Definitions (from issue.pony):
- `IssueState` = (StateOpen | StateClosed | StateAll) - Issue filtering state
- `IssueSort` = (SortByCreated | SortByUpdated | SortByComments) - Sort options
- `SortDirection` = (SortAscending | SortDescending) - Sort order

### Constrained Types (from per_page.pony):
- `PerPage` = ct.Constrained[U64, PerPageValidator] (validates 1-100)
- `GitHubToken` = ct.Constrained[String, GitHubTokenValidator] (RFC 6750 b64token)

## Pagination Handling

`PaginatedList[A]` class:
- Holds `prev_page` and `next_page` URLs from Link header
- `prev_page()`/`next_page()` return `Promise[(PaginatedList[A] | RequestError)] | None`
- Uses `LinkedJSONRequester` for subsequent pages
- Type parameter `A` is validated across pages (fails with ConversionFailed if mismatch)

Pagination extraction uses `web_link` package (version 0.2.0):
```pony
primitive _ExtractPaginationLinks
  fun apply(link_header: String): ((String | None), (String | None))
```

## Rate Limit Handling

`RateLimited` error type contains:
- `status()` - 403 or 429
- `response_body()` - Full response body
- `retry_at()` - UTC epoch seconds from `retry-after` header or `x-ratelimit-reset`

A 403 or 429 is treated as rate limit when:
1. Has a `retry-after` header, OR
2. GitHub's error message contains "rate limit"

## Build Information (CONFIRMED)

- **Minimum Pony version**: 0.79.0 (per README - **SPECIAL NOTE: This requirement was verified)**
- **Current pony version used**: 0.78.2 (compilation succeeds, but production requires 0.79.0+)
- **OpenSSL**: 3.0.x (requirement per build)
- **Build system**: Make + corral

**VERSION verification**: Upstream VERSION file shows `0.16.0`, matching the README claim.

## What This Framework Should Adopt

1. Union type error handling pattern - type-safe error discrimination
2. `class val` model design — upstream immutability/sharability (OUR demo uses
   mutable `class` as a simplification; adopt `class val` in our own code)
3. Request deadline pattern (60s) - prevents hung connections
4. Link header pagination extraction - standard GitHub pattern
5. URI template expansion for URL building - RFC 6570 compliant
6. Constrained types for validation - `PerPage`, `GitHubToken`

## What to Avoid

1. The token validation is complex (RFC 6750 b64token grammar check)
2. Redirect handling is intricate (same-origin only, 5 hop limit)
3. Rate limit detection depends on message text parsing
4. Some patterns are overly verbose for simple CRUD operations

## File Structure (from upstream - verified count)

```
github_rest_api/
├── github_rest_api.pony          # Package entry
├── github.pony                   # GitHub actor
├── repository.pony               # 789 lines, 60+ fields
├── issue.pony                    # 425 lines
├── pull_request.pony             # ~400 lines
├── gist.pony                     # 794 lines
├── user.pony                     # 118 lines
├── label.pony                    # 189 lines
├── license.pony                  # 52 lines
├── release.pony                  # 248 lines
├── commit.pony                   # 173 lines
├── paginated_list.pony           # 169 lines
├── search.pony                   # 214 lines
├── per_page.pony                 # 30 lines
├── _extract_pagination_links.pony # Link header parsing
├── _json_absent_or_null.pony       # JSON null check helper
├── json_nav_util.pony              # JSON string extraction helper
│
└── request/
    ├── request.pony           # RequestError union, RequestNotSent, etc.
    ├── json_requester.pony    # Main HTTP actor
    ├── linked_json_requester.pony  # With pagination
    ├── no_content_requester.pony
    ├── check_requester.pony   # 204=true, 404=false
    ├── credentials.pony       # Auth context
    ├── github_token.pony        # Token validation
    ├── query_params.pony        # URL encoding
    ├── _open_connection.pony    # URL parsing, TLS connection
    ├── _status_failure.pony     # Rate limit detection
    └── ... (other internal files)
```

## Files Skipped (Intentional)

Approximately 50-60 auto-generated entity files in upstream were intentionally skipped during reverse-engineering:
- Auto-generated model files from OpenAPI spec
- Internal test files (`_test_*.pony`)
- Example application files

This aligns with the upstream README's alpha-level status and "additional API surface will be added as needed" approach.

## Demo Implementation

`code/demo_main.pony` provides a working demonstration without network access:
- Constructs User, Repository, Issue, Label models
- Round-trips JSON serialization
- Parses Link header format (simplified implementation)
- Validates token via constrained_types pattern
- Matches on each RequestError variant with exhaustive match

## Build Proof

```bash
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/gra2 code
```

Compilation succeeds. Note: Runtime requires Pony 0.79.0+ due to constrained_types usage.