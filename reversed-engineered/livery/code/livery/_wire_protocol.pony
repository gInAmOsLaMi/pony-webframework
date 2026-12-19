use json = "json"

primitive _WireProtocol
  """
  JSON encoding/decoding for the browser<->server messages.

  Server -> client frames (all carry a string tag `"t"`):
  - `render`       `{t:render, html}`            full-HTML fallback
  - `render_full`  `{t:render_full, s:[..], d:[..]}` split first/template change
  - `render_diff`  `{t:render_diff, d:{idx:val}}`  changed dynamic slots
  - `push`         `{t:push, e:name, p:payload}`  server-initiated event
  - `heartbeat_ack` `{t:heartbeat_ack}`
  - `error`        `{t:error, reason}`

  Client -> server frames:
  - `event`        `{t:event, e:name, p:payload, c?:componentId}`
  - `heartbeat`    `{t:heartbeat}`

  `render_diff` keys the changes by the stringified slot index because JSON
  object keys must be strings; the client parses them back. The `c` field is
  optional and, when present, must be a string; a non-string `c` is a decode
  error (see `_decode_event`).
  """

  fun encode_render(html: String val): String val =>
    json.JSONObject
      .update("t", "render")
      .update("html", html)
      .print()

  fun encode_render_full(statics: Array[String] val,
    dynamics: Array[String] val): String val
  =>
    var s_arr = json.JSONArray
    for s in statics.values() do
      s_arr = s_arr.push(s)
    end
    var d_arr = json.JSONArray
    for d in dynamics.values() do
      d_arr = d_arr.push(d)
    end
    json.JSONObject
      .update("t", "render_full")
      .update("s", s_arr)
      .update("d", d_arr)
      .print()

  fun encode_render_diff(
    changes: Array[(USize, String)] val): String val
  =>
    var d_obj = json.JSONObject
    for (idx, value) in changes.values() do
      d_obj = d_obj.update(idx.string(), value)
    end
    json.JSONObject
      .update("t", "render_diff")
      .update("d", d_obj)
      .print()

  fun encode_heartbeat_ack(): String val =>
    json.JSONObject
      .update("t", "heartbeat_ack")
      .print()

  fun encode_push_event(event: String val, payload: json.JSONValue)
    : String val
  =>
    json.JSONObject
      .update("t", "push")
      .update("e", event)
      .update("p", payload)
      .print()

  fun encode_error(reason: String val): String val =>
    json.JSONObject
      .update("t", "error")
      .update("reason", reason)
      .print()

  fun decode_client_message(data: String val)
    : (_ClientMessage | _WireError)
  =>
    """
    Parse and dispatch a client frame. Returns a typed message or a `_WireError`
    carrying a human-readable reason. All failure modes are total: the only
    ways in are a non-object JSON, a missing/non-string `t`, or an unknown type.
    """
    let obj =
      match json.JSONParser.parse(data)
      | let o: json.JSONObject => o
      else return _WireError("invalid JSON or not an object")
      end

    let msg_type: json.JSONValue =
      try obj("t")?
      else return _WireError("missing 't' field")
      end

    match msg_type
    | let t: String =>
      match t
      | "event" => _decode_event(obj)
      | "heartbeat" => _HeartbeatMessage
      else
        _WireError("unknown message type: " + t)
      end
    else
      _WireError("'t' field is not a string")
    end

  fun _decode_event(obj: json.JSONObject): (_EventMessage | _WireError) =>
    let event_name: json.JSONValue =
      try obj("e")?
      else return _WireError("event missing 'e' field")
      end

    match event_name
    | let e: String =>
      // `p` is optional; absent payload becomes JSON null.
      let p: json.JSONValue = try obj("p")? else None end
      // `c` (component target) is optional; present-but-not-a-string is an
      // error rather than silently ignoring the target.
      let target: (String val | None) =
        try
          match obj("c")?
          | let c: String => c
          else return _WireError("event 'c' field is not a string")
          end
        else
          None
        end
      _EventMessage(e, p, target)
    else
      _WireError("event 'e' field is not a string")
    end

type _ClientMessage is (_EventMessage | _HeartbeatMessage)

class val _EventMessage
  let event: String val
  let payload: json.JSONValue
  let target: (String val | None)

  new val create(
    event': String val,
    payload': json.JSONValue,
    target': (String val | None) = None)
  =>
    event = event'
    payload = payload'
    target = target'

primitive _HeartbeatMessage

class val _WireError
  let reason: String val

  new val create(reason': String val) =>
    reason = reason'