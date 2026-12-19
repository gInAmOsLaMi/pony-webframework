use json = "json"
use templates = "templates"

trait LiveView
  """
  Server-side view that owns state and renders HTML for one connection.

  Lifecycle (driven by `_Connection`):

  - `mount` runs once when the connection opens (or under `PageRenderer` for
    HTTP first paint). Set initial state with `socket.assign()`.
  - `handle_event` runs per client UI event. Mutate assigns; the framework
    re-renders if anything changed.
  - `handle_info` runs for server-pushed messages (PubSub / timers). Default is
    a no-op so simple views can omit it.
  - `render` produces the full HTML. `box` receiver = cannot mutate assigns
    during render, which keeps render a pure function of state and prevents a
    render side effect from marking assigns dirty and causing feedback loops.
  - `render_parts` (optional) enables split rendering; returning false keeps the
    cheap full-HTML path.

  Wire contract with the browser: `render()` must return exactly one root
  element so morphdom can patch it in place. Multiple roots break patching.
  """

  fun ref mount(socket: Socket ref)
    """
    Initialize assigns. Use `socket.connected()` to branch between the
    WebSocket mount (true) and the HTTP `PageRenderer` mount (false), e.g. to
    skip PubSub subscriptions during first paint (there is no socket to deliver
    to yet).
    """

  fun ref handle_event(
    event: String val,
    payload: json.JSONValue,
    socket: Socket ref)
  =>
    """
    Respond to a client event. `payload` is the JSON the browser attached
    (`lv-value-*` attrs for clicks, named form fields for change/submit).
    Default is a no-op so views that ignore events don't implement it.
    """
    None

  fun ref handle_info(message: Any val, socket: Socket ref) =>
    """
    Receive an externally pushed message (`PubSub.publish` or
    `InfoReceiver.info`). `message` is `Any val`, so dispatch on its runtime
    type. Default is a no-op.
    """
    None

  fun box render(assigns: Assigns box): String ?
    """
    Full HTML for the current state. Partial: rendering can fail (e.g. a missing
    template variable). On failure the framework keeps the last successfully
    rendered HTML and informs the client rather than showing a broken diff.
    """

  fun box render_parts(assigns: Assigns box,
    sink: templates.TemplateSink ref): Bool
  =>
    """
    Drive `sink` with static/dynamic segments for split rendering. Return true if
    the sink was driven (framework sends only changes); return false (default) to
    fall back to full `render()`.

    Canonical implementation:

        try
          _template.render_to(sink, assigns.template_values())?
          true
        else
          false
        end
    """
    false