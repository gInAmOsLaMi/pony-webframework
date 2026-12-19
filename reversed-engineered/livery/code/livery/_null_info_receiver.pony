actor _NullInfoReceiver is InfoReceiver
  """
  Discards everything. `Socket._for_render` (the PageRenderer path) points its
  `_self` here so a disconnected socket still satisfies the `InfoReceiver`
  field. Because `PageRenderer` runs in a single synchronous call and never
  hands `socket.self()` to another actor, nothing is actually sent here; it
  exists to keep the type uniform without a nullable field.
  """
  new create() => None
  be info(message: Any val) => None