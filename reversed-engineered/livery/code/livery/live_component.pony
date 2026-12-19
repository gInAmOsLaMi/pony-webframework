use json = "json"

trait LiveComponent
  """
  A stateful component embedded in a `LiveView`, registered per connection via
  `Socket.register_component`.

  Each component has its own `Assigns`, its own render, and receives events
  targeted with `lv-target="<id>"`. A component never talks to PubSub or the
  socket directly — those are connection-level concerns owned by the parent
  view. The parent feeds a component via `Socket.update_component`.

  Safety of composing component output: the parent inserts a component's HTML
  as *unescaped* markup, which is safe only because the component rendered
  through `HTMLTemplate` (auto-escaping) itself. A component that renders raw
  untrusted data would leak that XSS into the parent — the framework can't see
  this, so it's a documented contract on the component author.
  """

  fun ref mount(socket: ComponentSocket ref)
    """
    Called once at registration. Set initial state.

    Note: the framework calls the component's initial `render` right after
    `mount` (see `_ComponentRegistry.register`). If that render throws, the
    component is still registered with empty cached HTML and a
    `component_render_failed` error is queued — the next cycle retries.
    """

  fun ref update(socket: ComponentSocket ref) =>
    """
    Called after the parent applied new data via `update_component`. `socket`
    already reflects the updated assigns; recompute derived state here. Default
    no-op.
    """
    None

  fun ref handle_event(
    event: String val,
    payload: json.JSONValue,
    socket: ComponentSocket ref)
    """
    Respond to an `lv-target`-ed event for this component.
    """

  fun box render(assigns: Assigns box): String ?
    """
    Component HTML. Same contract as `LiveView.render`: partial, `box` receiver,
    single root not required (it's composed, not morphdom-patched directly).
    """