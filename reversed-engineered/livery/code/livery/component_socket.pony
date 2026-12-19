use templates = "templates"
use json = "json"

class ComponentSocket
  """
  The handle passed to a `LiveComponent`'s lifecycle methods.

  Deliberately narrower than `Socket`: components get assign management and
  `push_event`, but NOT PubSub or `InfoReceiver`. Connection-level capabilities
  (subscribing to topics, getting a shareable self-reference) belong to the
  parent view so that component code can't leak a connection reference or
  subscribe the component to topics it can't clean up. This is a safety boundary,
  not just convenience.

  A fresh `ComponentSocket` is constructed per call (mount/update/handle_event);
  it holds only references to `Assigns` and the connection's pending-event queue,
  so it carries no component identity and components must not store it.
  """
  let _assigns: Assigns ref
  let _pending_events: Array[(String val, json.JSONValue)] ref

  new create(assigns: Assigns ref,
    pending_events: Array[(String val, json.JSONValue)] ref)
  =>
    _assigns = assigns
    _pending_events = pending_events

  fun ref assign(key: String,
    value: (String | templates.TemplateValue))
  =>
    """
    Set a component assign; marks the component's assigns changed.
    """
    _assigns.update(key, value)

  fun box get_assign(key: String): templates.TemplateValue ? =>
    """
    Read a component assign.
    """
    _assigns(key)?

  fun ref push_event(event: String val, payload: json.JSONValue) =>
    """
    Queue a server->client event. Flushed by the parent connection after the
    current render cycle (shared queue with the parent `Socket.push_event`).
    """
    _pending_events.push((event, payload))