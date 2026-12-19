class val ConfigError
  """
  Returned by `Application.build()` when a route configuration error
  prevented compilation. Carries a human-readable message describing
  what went wrong.

  Common causes:
  - Empty group prefix (use app-level interceptors instead)
  - Special characters (`:` or `*`) in group prefix
  - Two groups with the same prefix
  - Conflicting param names at the same path position
  - Empty param or wildcard name
  - Segments after a wildcard
  """
  let message: String

  new val create(message': String) =>
    message = message'