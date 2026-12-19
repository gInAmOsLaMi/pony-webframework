interface val Factory
  """
  Produces a fresh `LiveView` for an incoming connection.

  Partial because construction can fail (e.g. a template that fails to parse).
  `_Connection` closes the socket with `factory_failed` if it raises.

  Structural typing lets a lambda be a factory, but remember the Pony quirk:
  call it as `factory()`, not `Factory()` (the latter would be parsed as a
  constructor on the type name).

      {(): LiveView ref^ ? => CounterView.create()? } val
  """
  fun apply(): LiveView ref^ ?
    """
    Create one new, unmounted LiveView instance.
    """