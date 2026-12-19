# Examples

Each `examples/<name>/main.pony` is a self-contained Pony program (has a `Main`
actor) that compiles against the re-implemented `../livery` package. The
`ws/` directory holds stdlib-only Python clients that drive the running servers
over a real WebSocket to assert the exact frame sequence.

| Example | Port | Route | Demonstrates |
|---|---|---|---|
| `smoke/` | — | — | Headless `PageRenderer`: view render, component embed, router, both error paths. `./smoke` exits non-zero on failure. |
| `counter/` | 8081 | `/counter` | Event-driven state + **split rendering** (`render_full` then `render_diff`). |
| `todo/` | 8086 | `/todo` | Stateful `LiveComponent`s: register/update/unregister + `lv-target` event routing. |
| `echo/` | 8087 | `/echo` | Live form input + server `push_event` ordering. |

## Build & run

From the `code/` package root (needs `_build_pkgs`; `make -C .. sandbox` once):

```sh
ponyc -Dopenssl_3.0.x -p ../_build_pkgs -o /tmp/lv examples/smoke
/tmp/lv/smoke                       # headless pass/fail

ponyc -Dopenssl_3.0.x -p ../_build_pkgs -o /tmp/lv examples/counter
/tmp/lv/counter &                   # ws://localhost:8081/counter
python3 examples/ws/counter_client.py
```

Same pattern for `todo` (8086) and `echo` (8087) with their respective
`ws/*_client.py`.

The `ws/*_client.py` scripts are plain Python (no pip deps): they do a raw
RFC6455 handshake and send masked text frames, then assert the decoded server
frames. They are the closest thing to an integration test for the wire protocol
and the diff engine, and were the primary way design inconsistencies were caught.

`index.html` in `counter/` is a minimal page that loads the real livery JS client
(`client/dist/livery.iife.js`, built separately from the upstream `client/` dir);
the Python clients exist because building the JS bundle is not required to verify
the server side.
