use "templates"
use "json"
use "net"
use "../../livery"

class TodoItem is LiveComponent
  """
  One todo item. `toggle` targets this component (via `lv-target`); `delete` has
  no target, so it routes to the parent view which owns component lifecycle.
  """
  let _t: HTMLTemplate val

  new create() ? =>
    _t =
      HTMLTemplate.parse(
        """
        <li>
          <span class="{{ css }}">{{ text }}</span>
          <button lv-click="toggle" lv-target="{{ id }}">{{ label }}</button>
          <button lv-click="delete" lv-value-id="{{ id }}">x</button>
        </li>
        """)?

  fun ref mount(socket: ComponentSocket ref) =>
    socket.assign("css", "")
    socket.assign("label", "Done")

  fun ref update(socket: ComponentSocket ref) =>
    try
      let done = socket.get_assign("done")?.string()? == "true"
      socket.assign("css", if done then "done" else "" end)
      socket.assign("label", if done then "Undo" else "Done" end)
    end

  fun ref handle_event(
    event: String val,
    payload: JSONValue,
    socket: ComponentSocket ref)
  =>
    match event
    | "toggle" =>
      try
        let done = socket.get_assign("done")?.string()? == "true"
        socket.assign("done", if done then "false" else "true" end)
        socket.assign("css", if not done then "done" else "" end)
        socket.assign("label", if not done then "Undo" else "Done" end)
      end
    end

  fun box render(assigns: Assigns box): String ? =>
    _t.render(assigns.template_values())?

class TodoListView is LiveView
  """
  Manages a dynamic list of `TodoItem` components. Demonstrates the full
  component lifecycle: register, update, unregister, and composing component
  HTML into the parent through `assigns.component_html`.
  """
  let _t: HTMLTemplate val
  var _next_id: USize = 1
  var _ids: Array[String] ref = Array[String]

  new create() ? =>
    _t =
      HTMLTemplate.parse(
        """
        <div>
          <h1>Todo</h1>
          <form lv-submit="add">
            <input name="text" />
            <button type="submit">Add</button>
          </form>
          <ul>{{ items }}</ul>
          <p>{{ count }} items</p>
        </div>
        """)?

  fun ref mount(socket: Socket ref) =>
    socket.assign("count", "0")

  fun ref handle_event(
    event: String val,
    payload: JSONValue,
    socket: Socket ref)
  =>
    let nav = JSONNav(payload)
    match event
    | "add" =>
      try
        let text = nav("text").as_string()?
        if text.size() > 0 then
          let id: String val = "todo-" + _next_id.string()
          _next_id = _next_id + 1
          let item = TodoItem.create()?
          if socket.register_component(id, item) then
            socket.update_component(
              id,
              recover val
                Array[(String, (String | TemplateValue))]
                  .> push(("id", id))
                  .> push(("text", text))
                  .> push(("done", "false"))
              end)
            _ids.push(id)
            socket.assign("count", _ids.size().string())
          end
        end
      end
    | "delete" =>
      try
        let id = nav("id").as_string()?
        socket.unregister_component(id)
        let next = Array[String]
        for e in _ids.values() do
          if e != id then next.push(e) end
        end
        _ids = next
        socket.assign("count", _ids.size().string())
      end
    end

  fun box _values(assigns: Assigns box): TemplateValues =>
    let vals = assigns.render_values()
    var items = ""
    for id in _ids.values() do
      try items = items + assigns.component_html(id)? end
    end
    vals.unescaped("items", items)
    vals

  fun box render(assigns: Assigns box): String ? =>
    _t.render(_values(assigns))?

  fun box render_parts(assigns: Assigns box,
    sink: TemplateSink ref): Bool
  =>
    try
      _t.render_to(sink, _values(assigns))?
      true
    else
      false
    end

actor Main
  new create(env: Env) =>
    let router = Router
    router.route("/todo",
      {(): LiveView ref^ ? => TodoListView.create()? } val)

    Listener(
      TCPListenAuth(env.root),
      "0.0.0.0",
      "8086",
      router.build(),
      PubSub,
      env.err)