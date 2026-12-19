use templates = "templates"
use json = "json"

class Socket
  """
  The user-facing handle passed to a `LiveView`'s lifecycle methods. Wraps the
  connection's `Assigns` plus framework actions: assign/get, push_event,
  self()/subscribe/unsubscribe, and component management.

  Two construction modes:
  - `create` — a live WebSocket connection: `_connected` true, real
    `InfoReceiver`, real `PubSub`, and a `_ComponentRegistry` that shares the
    connection's pending-event queue.
  - `_for_render` — the `PageRenderer` path: `_connected` false, a null
    receiver, no PubSub, and a throwaway component registry. `subscribe`/
    `unsubscribe`/`push_event` are still callable but are inert (PubSub is None
    so subscribe is a no-op; pushes land in a queue nobody flushes). This lets a
    single `mount` implementation serve both HTTP and WebSocket without nil
    checks, by branching on `connected()`.
  """
  let _assigns: Assigns ref
  let _pending_events: Array[(String val, json.JSONValue)] ref
  let _self: InfoReceiver tag
  let _pub_sub: (PubSub tag | None)
  let _connected: Bool
  let _components: _ComponentRegistry ref

  new create(
    assigns: Assigns ref,
    pending_events: Array[(String val, json.JSONValue)] ref,
    self': InfoReceiver tag,
    pub_sub: PubSub tag,
    components: _ComponentRegistry ref)
  =>
    _assigns = assigns
    _pending_events = pending_events
    _self = self'
    _pub_sub = pub_sub
    _connected = true
    _components = components

  new _for_render(assigns: Assigns ref,
    pending_events: Array[(String val, json.JSONValue)] ref)
  =>
    _assigns = assigns
    _pending_events = pending_events
    _self = _NullInfoReceiver
    _pub_sub = None
    _connected = false
    _components = _ComponentRegistry(pending_events)

  fun ref assign(key: String,
    value: (String | templates.TemplateValue))
  =>
    """
    Set an assign; framework re-renders after the handler if `changed()` is true.
    """
    _assigns.update(key, value)

  fun box get_assign(key: String): templates.TemplateValue ? =>
    """
    Read an assign.
    """
    _assigns(key)?

  fun ref push_event(event: String val, payload: json.JSONValue) =>
    """
    Queue a server-initiated client event (`on(name, cb)` in the JS client).
    Flushed after the current render cycle.

    Inert on a disconnected socket: the push is appended to a queue that
    `PageRenderer` never flushes (there is no socket to write to).
    """
    _pending_events.push((event, payload))

  fun box self(): InfoReceiver tag =>
    """
    Shareable handle for this connection; pass to external actors to deliver
    `handle_info` messages. Returns the null receiver on a disconnected socket.
    """
    _self

  fun box connected(): Bool =>
    """
    True iff backed by a live WebSocket. False during `PageRenderer` HTTP render.
    """
    _connected

  fun ref subscribe(topic: String) =>
    """
    Subscribe the connection to a PubSub topic. No-op when disconnected.
    """
    match _pub_sub
    | let ps: PubSub tag => ps.subscribe(topic, _self)
    end

  fun ref unsubscribe(topic: String) =>
    """
    Unsubscribe from a topic. No-op when disconnected.
    """
    match _pub_sub
    | let ps: PubSub tag => ps.unsubscribe(topic, _self)
    end

  fun ref register_component(id: String,
    component: LiveComponent ref): Bool
  =>
    """
    Register and mount a component; returns false at the per-connection cap. A
    duplicate id replaces the previous component. See `_ComponentRegistry`.
    """
    _components.register(id, component)

  fun ref unregister_component(id: String) =>
    """
    Remove a component; events targeting the id then error.
    """
    _components.unregister(id)

  fun ref update_component(id: String,
    data: Array[(String, (String | templates.TemplateValue))] val)
  =>
    """
    Apply data to a component's assigns and call its `update` callback. No-op if
    the id is unknown.
    """
    _components.update(id, data)

  fun ref _prepare_render() =>
    """
    Framework-internal (`PageRenderer`): render components and copy their HTML
    into assigns so the parent's `render()` can embed it. Component render errors
    are dropped here — there is no WebSocket to report them on during HTTP
    first paint.
    """
    _components.render_all()
    _components.flush_render_errors()
    _components.populate_component_html(_assigns)