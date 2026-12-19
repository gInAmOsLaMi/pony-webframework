"""
Headless smoke test for the livery re-implementation.

Exercises the parts of the framework that do NOT require a live WebSocket:
`PageRenderer` (HTTP first paint), the component registry through a mounted
view, the router, and both `PageRenderer` failure paths. Run it as a binary:

    ./smoke && echo "SMOKE OK"

Prints `SMOKE FAILED: <reason>` and exits non-zero on any mismatch. This is the
proof that the library links and its render pipeline actually runs, independent
of any browser.
"""

use "templates"
use "json"
use "../../livery"

class \nodoc\ HelloView is LiveView
  let _t: HTMLTemplate val
  new create() ? =>
    _t = HTMLTemplate.parse("<p>hello, {{ name }}</p>")?
  fun ref mount(socket: Socket ref) => socket.assign("name", "world")
  fun ref handle_event(e: String val, p: JSONValue, s: Socket ref) => None
  fun box render(a: Assigns box): String ? => _t.render(a.template_values())?

class \nodoc\ TextComp is LiveComponent
  let _t: HTMLTemplate val
  new create() ? =>
    _t = HTMLTemplate.parse("<span>[{{ text }}</span>")?
  fun ref mount(socket: ComponentSocket ref) => None
  fun ref handle_event(e: String val, p: JSONValue,
    socket: ComponentSocket ref) => None
  fun box render(a: Assigns box): String ? => _t.render(a.template_values())?

class \nodoc\ WithComponentView is LiveView
  """
  Parent view that registers a component during `mount` and embeds its HTML.
  Proves the registry + populate + `assigns.component_html` path works under
  `PageRenderer` (i.e. without a socket).
  """
  let _t: HTMLTemplate val
  new create() ? =>
    _t = HTMLTemplate.parse("<div>{{ body }}</div>")?
  fun ref mount(socket: Socket ref) =>
    // `mount` is not partial, so a throwing component constructor must be
    // handled locally. In practice the template parses fine.
    try
      let comp = TextComp.create()?
      if socket.register_component("c1", comp) then
        socket.update_component(
          "c1",
          recover val
            Array[(String, (String | TemplateValue))].> push(("text", "hi"))
          end)
      end
    end
  fun ref handle_event(e: String val, p: JSONValue, s: Socket ref) => None
  fun box render(a: Assigns box): String ? =>
    let vals = a.render_values()
    var body = ""
    try body = a.component_html("c1")? end
    vals.unescaped("body", body)
    _t.render(vals)?

class \nodoc\ BadRenderView is LiveView
  """
  Constructs fine (template parse keeps the ctor partial) but `render` always
  raises, to exercise the `PageRenderFailed` path.
  """
  let _t: HTMLTemplate val
  new create() ? =>
    _t = HTMLTemplate.parse("<p>hi</p>")?
  fun ref mount(socket: Socket ref) => None
  fun ref handle_event(e: String val, p: JSONValue, s: Socket ref) => None
  fun box render(a: Assigns box): String ? => error

class \nodoc\ BrokenFactory is Factory
  fun apply(): LiveView ref^ ? => error

actor Main
  new create(env: Env) =>
    var failed = false

    // 1. Plain PageRenderer render.
    let f: Factory = {(): LiveView ref^ ? => HelloView.create()? } val
    match \exhaustive\ PageRenderer.render(f)
    | let html: String val =>
      if not html.contains("hello, world") then
        env.out.print("SMOKE FAILED: unexpected plain render: " + html)
        failed = true
      else
        env.out.print("plain render  -> " + html)
      end
    | let err: PageRenderError =>
      env.out.print("SMOKE FAILED: plain render errored: " + err.string())
      failed = true
    end

    // 2. PageRenderer with a mounted component (registry path).
    let f2: Factory =
      {(): LiveView ref^ ? => WithComponentView.create()? } val
    match \exhaustive\ PageRenderer.render(f2)
    | let html: String val =>
      if not html.contains("[hi") then
        env.out.print("SMOKE FAILED: component not embedded: " + html)
        failed = true
      else
        env.out.print("component     -> " + html)
      end
    | let err: PageRenderError =>
      env.out.print("SMOKE FAILED: component render errored: " + err.string())
      failed = true
    end

    // 3. Router exact match + query strip + no match.
    let r = Router
    r.route("/counter", f)
    let routes = r.build()
    if routes("/counter?x=1") is None then
      env.out.print("SMOKE FAILED: router missed query-stripped path")
      failed = true
    end
    if routes("/nope") isnt None then
      env.out.print("SMOKE FAILED: router matched unknown path")
      failed = true
    end
    env.out.print("router        -> ok")

    // 4. Failure paths.
    match \exhaustive\ PageRenderer.render(BrokenFactory)
    | PageRenderFactoryFailed => env.out.print("factory fail  -> ok")
    else
      env.out.print("SMOKE FAILED: expected factory_failed")
      failed = true
    end

    match \exhaustive\ PageRenderer.render(
      {(): LiveView ref^ ? => BadRenderView.create()? } val)
    | PageRenderFailed => env.out.print("render fail   -> ok")
    else
      env.out.print("SMOKE FAILED: expected render_failed")
      failed = true
    end

    if failed then
      env.exitcode(1)
    end