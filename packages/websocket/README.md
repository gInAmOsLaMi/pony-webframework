# websocket

A WebSocket server for Pony, implementing RFC 6455: the handshake, frame
encoding and parsing, fragment reassembly, UTF-8 validation, and the close-code
vocabulary.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use websocket = "websocket"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

A WebSocket server upgrades an HTTP connection and then speaks the WebSocket
protocol. The close codes are primitives that implement `Stringable`:

```pony
use websocket = "websocket"

// Close codes from RFC 6455.
let normal: websocket.Stringable = websocket.CloseNormal
let going_away: websocket.Stringable = websocket.CloseGoingAway
let too_big: websocket.Stringable = websocket.CloseMessageTooBig
```

The frame parser, reassembler, and encoder are internal (`_`-prefixed); the
public surface is the server, the upgrade request, and the close codes. Wire it
into the `webserver` package's HTTP server to upgrade connections.