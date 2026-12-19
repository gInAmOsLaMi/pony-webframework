use "templates"
use "json"
use "net"
use "../../livery"

class EchoView is LiveView
  """
  An echo LiveView: type into the field, the server reflects the text back.
  Uses `lv-change` so an event fires on every keystroke. Also demonstrates a
  server-initiated `push_event` on submit.
  """
  let _t: HTMLTemplate val

  new create() ? =>
    _t =
      HTMLTemplate.parse(
        """
        <div>
          <h1>Echo</h1>
          <input lv-change="typing" name="text" value="{{ text }}" />
          <p>You typed: {{ text }}</p>
          <p>Length: {{ len }}</p>
        </div>
        """)?

  fun ref mount(socket: Socket ref) =>
    socket.assign("text", "")
    socket.assign("len", "0")

  fun ref handle_event(
    event: String val,
    payload: JSONValue,
    socket: Socket ref)
  =>
    let nav = JSONNav(payload)
    try
      let text = nav("text").as_string()?
      socket.assign("text", text)
      socket.assign("len", text.size().string())
      if event == "typing" then
        socket.push_event("typed",
          JSONObject.update("length", text.size().i64()))
      end
    end

  fun box render(assigns: Assigns box): String ? =>
    _t.render(assigns.template_values())?

  fun box render_parts(assigns: Assigns box,
    sink: TemplateSink ref): Bool
  =>
    try
      _t.render_to(sink, assigns.template_values())?
      true
    else
      false
    end

actor Main
  new create(env: Env) =>
    let router = Router
    router.route("/echo",
      {(): LiveView ref^ ? => EchoView.create()? } val)

    Listener(
      TCPListenAuth(env.root),
      "0.0.0.0",
      "8087",
      router.build(),
      PubSub,
      env.err)