use "collections"
use templates = "templates"
use json = "json"

class _ComponentRegistry
  """
  Per-connection registry of `LiveComponent` instances. Owned by `_Connection`;
  shared reference to the connection's `_pending_events` so a component's
  `push_event` lands in the same queue as the parent's.

  Responsibilities:
  - lifecycle: register (mount + initial render), update, unregister
  - event routing by id
  - render-all + cached HTML for unchanged components
  - a hard cap (`_max_components`, default 256) to bound per-connection memory

  Ordering rules that matter for correctness:
  - `register` mounts the component and immediately renders it once so
    `last_html` is populated before the parent's first render embeds it. A failed
    initial render leaves `last_html` empty and queues an error; the component is
    still registered so it can recover next cycle.
  - A duplicate id REPLACES the entry (mount runs again for the new instance);
    replacement is allowed even at the cap, so a server can't be locked out of
    updating existing components by exhausting the cap with new ids.
  - `render_all` re-renders only components whose assigns are dirty and returns
    whether any changed — the caller ORs that into its own re-render decision so
    a parent whose own assigns are unchanged still sends the new component HTML.
  """
  let _entries: Map[String, _ComponentEntry ref] ref
  let _max_components: USize
  let _pending_events: Array[(String val, json.JSONValue)] ref
  var _render_errors: Array[String val] ref

  new create(
    pending_events: Array[(String val, json.JSONValue)] ref,
    max_components: USize = 256)
  =>
    _entries = Map[String, _ComponentEntry ref]
    _max_components = max_components
    _pending_events = pending_events
    _render_errors = Array[String val]

  fun ref register(id: String, component: LiveComponent ref): Bool =>
    """
    Mount + initial-render and store the component. Returns false only when at
    capacity and `id` is new.
    """
    if (_entries.size() >= _max_components) and
      (not _entries.contains(id))
    then
      return false
    end
    let assigns = Assigns
    let socket = ComponentSocket(assigns, _pending_events)
    component.mount(socket)
    let entry = _ComponentEntry(component, assigns)
    try
      entry.last_html = component.render(assigns)?
    else
      _render_errors.push("component_render_failed:" + id)
    end
    assigns.clear_changes()
    _entries(id) = entry
    true

  fun ref unregister(id: String) =>
    """
    Remove a component; its cached HTML goes with it.
    """
    try _entries.remove(id)? end

  fun ref update(id: String,
    data: Array[(String, (String | templates.TemplateValue))] val)
  =>
    """
    Apply parent-supplied data then call the component's `update`. Marks assigns
    dirty so `render_all` re-renders it. No-op if the id is unknown (a parent
    updating an unregistered component is ignored, not an error).
    """
    try
      let entry = _entries(id)?
      for (key, value) in data.values() do
        entry.assigns.update(key, value)
      end
      let socket = ComponentSocket(entry.assigns, _pending_events)
      entry.component.update(socket)
    end

  fun ref handle_event(
    id: String,
    event: String val,
    payload: json.JSONValue): Bool
  =>
    """
    Route a `lv-target`-ed event to a component. Returns false if the id is
    unknown, which the caller turns into an `unknown_component` wire error.
    """
    try
      let entry = _entries(id)?
      let socket = ComponentSocket(entry.assigns, _pending_events)
      entry.component.handle_event(event, payload, socket)
      true
    else
      false
    end

  fun ref render_all(): Bool =>
    """
    Re-render every dirty component, updating cached HTML. Returns true iff any
    component re-rendered. A failing component is cached as "" and queues an
    error rather than dropping the component.
    """
    var any_changed = false
    for (id, entry) in _entries.pairs() do
      if entry.assigns.changed() then
        try
          entry.last_html = entry.component.render(entry.assigns)?
        else
          entry.last_html = ""
          _render_errors.push("component_render_failed:" + id)
        end
        entry.assigns.clear_changes()
        any_changed = true
      end
    end
    any_changed

  fun ref flush_render_errors(): Array[String val] ref^ =>
    """
    Take-and-clear the accumulated component render errors so the caller can send
    them to the client.
    """
    let errors = _render_errors = Array[String val]
    errors

  fun box component_html(id: String): String val ? =>
    """
    A component's cached HTML, if registered.
    """
    _entries(id)?.last_html

  fun box has(id: String): Bool =>
    """
    Whether an id is registered.
    """
    _entries.contains(id)

  fun box size(): USize =>
    """
    Number of registered components.
    """
    _entries.size()

  fun box populate_component_html(assigns: Assigns ref) =>
    """
    Copy every component's cached HTML into the parent assigns' dedicated
    component-HTML namespace, so `render()`/`render_parts()` can read them via
    `assigns.component_html(id)`. Kept separate from user assigns to avoid
    name collisions.
    """
    for (id, entry) in _entries.pairs() do
      assigns._set_component_html(id, entry.last_html)
    end

class _ComponentEntry
  """
  One registered component: the instance, its assigns, and last HTML.
  """
  let component: LiveComponent ref
  let assigns: Assigns ref
  var last_html: String val

  new create(component': LiveComponent ref, assigns': Assigns ref) =>
    component = component'
    assigns = assigns'
    last_html = ""