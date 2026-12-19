# http

The HTTP/1.x vocabulary: request, response, headers, status codes, media types,
and the parsing and encoding behind them. This is the layer the `webserver` and
`websocket` packages build on.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use http = "http"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Dependencies

OpenSSL 3.x development headers, for TLS.

## Usage

```pony
use http = "http"

// Status codes are primitives that implement the Status interface.
let ok: http.Status = http.StatusOK
let not_found: http.Status = http.StatusNotFound

// Headers are a case-insensitive map.
let headers = http.Headers
headers.set("Content-Type", "text/plain")
```

The `Request` type carries the method, URI, version, headers, and cookies of an
incoming request. The `Response` side is built by the server packages; this
package defines the vocabulary they share.