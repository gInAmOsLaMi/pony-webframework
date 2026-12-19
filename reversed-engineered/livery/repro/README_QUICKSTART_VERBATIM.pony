use "templates"
use json = "json"
use "net"
use "livery"

class CounterView is LiveView
  let _template: HTMLTemplate val

  new create() ? =>
    _template = HTMLTemplate.parse(
      """
      <div>
        <h1>Count: {{ count }}</h1>
        <button lv-click="increment">+</button>
      </div>
      """)?

  fun ref mount(socket: Socket ref) =>
    socket.assign("count", "0")

  fun ref handle_event(event: String val, payload: json.JSONValue,
    socket: Socket ref)
  =>
    try
      let current = socket.get_assign("count")?.string()?.i64()?
      if event == "increment" then
        socket.assign("count", (current + 1).string())
      end
    end

  fun box render(assigns: Assigns box): String ? =>
    _template.render(assigns.template_values())?

actor Main
  new create(env: Env) =>
    let router = Router
    router.route("/counter",
      {(): LiveView ref^ ? => CounterView.create()?} val)

    let pub_sub = PubSub
    Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
      router.build(), pub_sub, env.err)

