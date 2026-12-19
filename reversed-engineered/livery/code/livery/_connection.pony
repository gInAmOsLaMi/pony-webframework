use mare = "mare"
use "net"
use json = "json"

actor _Connection is mare.WebSocketServerActor
  """
  One actor per connected client. Owns the `LiveView`, its `Assigns`, the
  `Socket`, the component registry, and the split-render sink.

  Threading / reentrancy model (why there are no data races here):
  - Everything runs inside this single actor's mailbox, so `_assigns`, `_view`,
    `_render_sink`, and `_components` are only ever touched by this actor.
    External actors reach the view ONLY through the `info` behavior, which is
    serialized against `on_text_message` by the mailbox. There is no shared
    mutable state across actors.
  - mare calls the `on_*` callbacks synchronously on this actor; they are `fun
    ref` (not behaviors). `info` is a `be` (behavior) and thus queued.

  Two-phase init: constructed on TCP accept (by `Listener`), but the view isn't
  created/routed until the handshake completes and `on_open` gets the URI. So
  `on_text_message`/`info` before `on_open` see `_view = None` and are no-ops —
  and they can't arrive before `on_open` anyway because the actor is single
  threaded.
  """
  var _ws: mare.WebSocketServer = mare.WebSocketServer.none()
  var _view: (LiveView ref | None) = None
  let _assigns: Assigns ref
  let _pending_events: Array[(String val, json.JSONValue)] ref
  let _socket: Socket ref
  // Authoritative full HTML of the last successful full-render. Recovery anchor:
  // if a later render() throws, we re-send this so the client DOM stays
  // consistent with the server's last good state. (Upstream maintained this
  // field but never read it; here it is used.) Only the full-HTML path writes it.
  var _last_html: String val = ""
  let _router: Routes val
  let _pub_sub: PubSub tag
  let _components: _ComponentRegistry ref
  let _render_sink: _RenderSink ref = _RenderSink

  new create(
    auth: TCPServerAuth,
    fd: U32,
    config: mare.WebSocketConfig val,
    routes: Routes val,
    pub_sub: PubSub tag)
  =>
    _assigns = Assigns
    _pending_events = Array[(String val, json.JSONValue)]
    _pub_sub = pub_sub
    _components = _ComponentRegistry(_pending_events)
    // `this` is used as the InfoReceiver tag for the socket.
    _socket = Socket(_assigns, _pending_events, this, _pub_sub, _components)
    _router = routes
    _ws = mare.WebSocketServer(auth, fd, this, config)

  fun ref _websocket(): mare.WebSocketServer =>
    _ws

  fun ref on_open(request: mare.UpgradeRequest val) =>
    // 1. Route: resolve a factory from the request path.
    let factory =
      match \exhaustive\ _router(request.uri)
      | let f: Factory => f
      | None =>
        _ws.send_text(_WireProtocol.encode_error("no_route"))
        _ws.close()
        return
      end

    // 2. Build the view (factory can fail -> close).
    let view =
      try factory()?
      else
        _ws.send_text(_WireProtocol.encode_error("factory_failed"))
        _ws.close()
        return
      end

    // 3. Mount, render components, surface any component render errors.
    view.mount(_socket)
    _components.render_all()
    for err in _components.flush_render_errors().values() do
      _ws.send_text(_WireProtocol.encode_error(err))
    end
    _components.populate_component_html(_assigns)

    // 4. First render: split if supported, else full HTML. A failed first render
    //    closes the socket (there is no last-good state to fall back to).
    if not _try_split_render(view) then
      try
        let html = view.render(_assigns)?
        _last_html = html
        _ws.send_text(_WireProtocol.encode_render(html))
      else
        _ws.send_text(_WireProtocol.encode_error("render_failed"))
        _ws.close()
        return
      end
    end
    _assigns.clear_changes()
    _assigns._clear_component_html()

    _view = view

    // 5. FIX vs upstream: flush any events the view pushed during `mount`.
    //    Upstream only flushed pending events inside `_maybe_rerender`, so a
    //    `socket.push_event(...)` issued in `mount` sat in the queue until some
    //    later event/info arrived (and was lost if none ever did).
    _flush_pending_events()

    match MakeIdleTimeout(60_000)
    | let t: IdleTimeout => _connection().idle_timeout(t)
    end

  fun ref on_text_message(data: String val) =>
    match _view
    | let v: LiveView ref =>
      match \exhaustive\ _WireProtocol.decode_client_message(data)
      | let msg: _EventMessage =>
        // Route to a component if the event carried a target, else to the view.
        match \exhaustive\ msg.target
        | let component_id: String =>
          if not _components.handle_event(
            component_id, msg.event, msg.payload)
          then
            _ws.send_text(
              _WireProtocol.encode_error("unknown_component"))
            return
          end
        | None =>
          v.handle_event(msg.event, msg.payload, _socket)
        end
        _maybe_rerender(v)
      | _HeartbeatMessage =>
        _ws.send_text(_WireProtocol.encode_heartbeat_ack())
      | let err: _WireError =>
        _ws.send_text(_WireProtocol.encode_error(err.reason))
      end
    end

  be info(message: Any val) =>
    """
    External message -> `handle_info`. Dropped if the view isn't mounted yet
    (can't happen before `on_open` due to single-threading, but guards the case
    where the socket opened and no view was created).
    """
    match _view
    | let v: LiveView ref =>
      v.handle_info(message, _socket)
      _maybe_rerender(v)
    end

  fun ref _maybe_rerender(v: LiveView ref) =>
    """
    Common post-handler path: render components, surface their errors, then
    re-render the parent if the parent OR the components changed, and finally
    flush any pushed events.
    """
    let components_changed = _components.render_all()
    for err in _components.flush_render_errors().values() do
      _ws.send_text(_WireProtocol.encode_error(err))
    end
    if _assigns.changed() or components_changed then
      _components.populate_component_html(_assigns)
      if not _try_split_render(v) then
        // Full-HTML path. Clear the split cache so a later switch back to split
        // rendering can't reuse stale statics/dynamics.
        _render_sink.clear()
        try
          let html = v.render(_assigns)?
          _last_html = html
          _ws.send_text(_WireProtocol.encode_render(html))
        else
          _ws.send_text(_WireProtocol.encode_error("render_failed"))
          // Recovery: re-send the last known-good full HTML so the client DOM is
          // guaranteed to match the server's last successful render. Idempotent
          // under morphdom when the client is already in that state.
          if _last_html.size() > 0 then
            _ws.send_text(_WireProtocol.encode_render(_last_html))
          end
        end
      end
      _assigns.clear_changes()
      _assigns._clear_component_html()
    end
    _flush_pending_events()

  fun ref _try_split_render(v: LiveView ref): Bool =>
    """
    Attempt split rendering. Returns true if the sink path handled the render
    (including the `_NoChange` case where nothing is sent). Returns false only if
    the view declined split rendering, so the caller falls back to full HTML.

    CHANGE vs upstream: no `_last_html = full_html()` here. Upstream rebuilt the
    entire HTML string on every split render purely to store it in a field that
    was never read — wasted O(size) work on the hot path of the exact optimization
    whose purpose is to avoid building full HTML. The split path sends the diff
    directly and stays out of `_last_html`.
    """
    _render_sink.begin()
    if v.render_parts(_assigns, _render_sink) then
      match \exhaustive\ _render_sink.result()
      | let full: _FullRender =>
        _ws.send_text(
          _WireProtocol.encode_render_full(full.statics, full.dynamics))
      | let diff: _SlotDiff =>
        _ws.send_text(
          _WireProtocol.encode_render_diff(diff.changes))
      | _NoChange => None
      end
      true
    else
      _render_sink.abandon()
      false
    end

  fun ref _flush_pending_events() =>
    for (event, payload) in _pending_events.values() do
      _ws.send_text(_WireProtocol.encode_push_event(event, payload))
    end
    _pending_events.clear()

  fun ref on_idle_timeout() =>
    _ws.close(mare.CloseGoingAway, "idle timeout")

  fun ref on_closed(close_status: mare.CloseStatus,
    close_reason: String val)
  =>
    // Clean up PubSub subscriptions on disconnect; the actor is otherwise
    // discarded by the runtime.
    _pub_sub.unsubscribe_all(this)