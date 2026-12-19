use json = "json"

type PageRenderError is (PageRenderFactoryFailed | PageRenderFailed)

primitive PageRenderFactoryFailed
  """
  The `Factory` raised while creating the view.
  """
  fun string(): String => "factory_failed"

primitive PageRenderFailed
  """
  The view's `render` raised.
  """
  fun string(): String => "render_failed"

primitive PageRenderer
  """
  Render a `LiveView` to a full HTML string with NO WebSocket — for server-side
  first paint. Build the HTML at HTTP request time, embed it in the page shell,
  and let the JS client morphdom-patch over it when the socket opens (identical
  initial HTML => no visible flash).

  Runs entirely synchronously: no actor, no mailbox, no split/diff state. It uses
  a *disconnected* `Socket` (`connected()` false, null receiver, no PubSub), so:
  - `mount` sees `connected() == false` and should skip `subscribe` (there is no
    live connection to receive pushes).
  - `push_event` during mount is appended to a queue that is never read.
  - Component render errors are dropped (no socket to report on).

  It calls `render()`, never `render_parts()` — split rendering is a socket-level
  optimization; HTTP first paint wants a single complete string.

  Design consequence to note: because `PageRenderer` constructs a fresh view and
  throws it away, any side effect in `mount` (e.g. registering external timers
  with `socket.self()`) is pointless during first paint and can leak a reference
  to the soon-collected actor. That's exactly why views must branch on
  `connected()` in `mount`.
  """

  fun render(factory: Factory): (String val | PageRenderError) =>
    """
    Build -> mount -> prepare components -> render. Returns HTML or a specific
    error so the caller can distinguish a broken factory from a broken render.
    """
    let view =
      try factory()?
      else return PageRenderFactoryFailed
      end
    let assigns = Assigns
    let pending_events = Array[(String val, json.JSONValue)]
    let socket = Socket._for_render(assigns, pending_events)
    view.mount(socket)
    socket._prepare_render()
    try
      view.render(assigns)?
    else
      PageRenderFailed
    end