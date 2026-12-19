class Router
  """
  Mutable builder that maps URL paths to `Factory` instances. Freeze into an
  immutable, sendable `Routes` with `build()` before handing it to `Listener`.

  Matching is exact on the path with any query string stripped; there is no
  path-parameter, prefix, or regex matching. A request to `/counter` and to
  `/counter?x=1` resolve identically; `/counter/5` does not match `/counter`.
  """
  let _routes: Array[(String, Factory)]

  new create() =>
    _routes = Array[(String, Factory)]

  fun ref route(path: String, factory: Factory) =>
    """
    Register `path` -> `factory`. Later registrations win on duplicates (the
    linear scan in `Routes.apply` returns the first match, so register unique
    paths).
    """
    _routes.push((path, factory))

  fun ref build(): Routes val =>
    """
    Copy into a fresh `iso` array and seal it as a `val` `Routes`. The copy is
    what makes the frozen table shareable: the builder can keep mutating its own
    array without affecting already-built routes.
    """
    let size = _routes.size()
    let r: Array[(String, Factory)] iso =
      recover iso Array[(String, Factory)](size) end
    for (p, f) in _routes.values() do
      r.push((p, f))
    end
    Routes(consume r)

class val Routes
  """
  Immutable, shareable route table produced by `Router.build()`.
  """
  let _routes: Array[(String, Factory)] val

  new val create(routes: Array[(String, Factory)] val) =>
    _routes = routes

  fun apply(path: String): (Factory | None) =>
    """
    Linear scan, matching on the path with the query string removed.

    `substring(0, find("?")?)` yields "" when `?` is at index 0 (a URI that is
    only a query), which simply fails to match a real route — correct behavior.
    A path without `?` falls to the `else` and uses the original string.
    """
    let clean: String val =
      try
        path.substring(0, path.find("?")?)
      else
        path
      end
    for (route_path, factory) in _routes.values() do
      if route_path == clean then
        return factory
      end
    end
    None