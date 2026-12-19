# Livery Re-implementation — Verification

This document records exactly how the re-implementation under `code/` was built
and tested, so any claim in `README.md` is backed by a reproducible command.
Everything below ran on Linux with `ponyc 0.78.2-656e891cf [release]`.

## Toolchain / dependencies

The re-implementation reuses the real upstream dependencies (it is not a mock):

- `templates` (→ `valbytes`) for `HTMLTemplate` + `TemplateSink`
- `mare` for the WebSocket server (`WebSocketServerActor`)
- stdlib `json`, `net`, `collections`, `time`

`json` ships with the Pony stdlib, so no vendoring is needed. The other three
are staged by symlinking the local clones under
`/home/pony/aslacradio/ponylang/` into `_build_pkgs/` (see `code/Makefile`,
target `sandbox`). This avoids `corral fetch`, which needs network.

```
_build_pkgs/templates -> /home/pony/aslacradio/ponylang/templates/templates
_build_pkgs/mare      -> /home/pony/aslacradio/ponylang/mare/mare
_build_pkgs/valbytes  -> /home/pony/aslacradio/ponylang/valbytes/valbytes
```

## Baseline sanity: upstream compiles through the same sandbox

Before writing anything, the upstream counter example was compiled through the
same `_build_pkgs` to prove the dependency wiring is correct:

```
ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv \
  /home/pony/aslacradio/ponylang/livery/examples/counter
# -> Linking /tmp/lv/counter   (OK)
```

## The re-implementation compiles

```
for ex in smoke counter todo echo; do
  ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv code/examples/$ex
done
# all four link; no errors, no warnings
```

## Headless behaviour (`smoke`)

`code/examples/smoke/main.pony` runs the non-socket pipeline through
`PageRenderer` (view render, component embed via the registry, router lookup,
and both failure paths):

```
$ /tmp/lv/smoke; echo "exit=$?"
plain render  -> <p>hello, world</p>
component     -> <div><span>[hi</span></div>
router        -> ok
factory fail  -> ok
render fail   -> ok
exit=0
```

This proves: factory→mount→render, component register/update/populate/`component_html`,
router exact+query-strip, and `PageRenderFactoryFailed` / `PageRenderFailed`.

## Live WebSocket round-trip (the diff engine over a real socket)

A stdlib-only WebSocket client (`code/examples/ws/counter_client.py`, raw RFC6455 handshake +
masked client frames) drives the running `counter` server.

```
$ /tmp/lv/counter & ; python3 code/examples/ws/counter_client.py
frame1: {"d":["0"],"s":["<div>\n  <h1>Count: ", "</h1>...\n</div>\n"],"t":"render_full"}
frame2: {"d":{"0":"1"},"t":"render_diff"}
frame3: {"d":{"0":"2"},"t":"render_diff"}
frame4: {"d":{"0":"1"},"t":"render_diff"}
frame5: {"t":"heartbeat_ack"}
WS ROUND-TRIP OK: render_full -> render_diff x3 -> heartbeat_ack
```

Observations that validate the split-render design:

- `statics == dynamics + 1` on the first render (`s` len 2, `d` len 1).
- `render_full` is sent once, then only `render_diff` with the changed slot
  index → value (`{"0": "1"}` ...). The single `{{ count }}` slot is index 0.
- `decrement` back to 1 produced `{"0":"1"}` — the diff is keyed by index, and
  index 0 correctly reverts.

`todo` exercises the component registry, event targeting, and the
`components_changed`-only re-render:

```
$ /tmp/lv/todo & ; python3 code/examples/ws/todo_client.py
open: render_full dynamics= ['', '0']
add diff:  {"d":{"1":"1","0":"<li>...lv-target=\"todo-1\"...buy milk...</li>\n"}, ...}
toggle diff: {"d":{"0":"<li>\n  <span class=\"done\">...>Undo</button>..."}, ...}
bad target:  {"reason":"unknown_component","t":"error"}
delete diff: {"d":{"1":"0","0":""},"t":"render_diff"}
TODO ROUND-TRIP OK: components register/update/render/toggle/unregister + event routing
```

Key checks:

- `add` (parent event) registered + updated a component whose HTML was embedded
  into the parent's `items` slot (index 0) and `count` (index 1).
- `toggle` carried `lv-target:"todo-1"`, routed to the component, mutated only
  the component's assigns; the parent's assigns were NOT dirty, yet a diff was
  still sent because `_maybe_rerender` ORs `components_changed` — verified live.
- a target for an unregistered component returns `error/unknown_component`.
- `delete` unregistered the component and the `items` slot reverted to `""`.

`echo` verifies server-pushed events are flushed after the render:

```
$ /tmp/lv/echo & ; python3 code/examples/ws/echo_client.py
open: render_full ['', '', '0']
diff: {'d':{'2':'2','1':'hi','0':'hi'},'t':'render_diff'}
push: {'e':'typed','p':{'length':2},'t':'push'}
ECHO ROUND-TRIP OK: render_diff then push (ordering verified)
```

This confirms the per-cycle ordering: DOM update first, then `push_event`
frames, matching the JS client's expectation.

## Proving the README upstream defect (file/line backed)

The upstream `README.md` quickstart calls `Listener(...)` with 5 arguments.
Compiled verbatim (with only the type-name casing fixed) against upstream
livery, it fails; adding the 6th (`PubSub`) makes it compile:

```
$ # README's call: Listener(auth, "0.0.0.0", "8081", router.build(), env.err)
Error: argument not assignable to parameter
   argument type is OutStream tag        # env.err landed on pub_sub: PubSub tag

$ # with PubSub added: Listener(auth, host, port, routes, PubSub, env.err)
(no errors)                              # compiles
```

See `README.md` → "Confirmed issues" for the full list and classification.
