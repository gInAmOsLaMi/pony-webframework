use stallion = "stallion"

class iso RouteGroup
  """
  A group of routes sharing a common path prefix and optional interceptors.

  Route groups let you factor out repeated prefixes and interceptors.
  Groups can be nested — inner groups inherit the outer group's prefix
  and interceptors, with outer interceptors running first.

  Route methods are `fun ref` — automatic receiver recovery allows calling
  them on an `iso` receiver since all arguments are `val`. Pass the group
  to `Application.group()` or an outer `RouteGroup.group()` when done —
  this consumes the group and flattens its routes.
  """
  let _prefix: String
  let _interceptors: (Array[RequestInterceptor val] val | None)
  let _response_interceptors: (Array[ResponseInterceptor val] val | None)
  embed _routes: Array[_RouteDefinition]
  embed _group_infos: Array[_GroupInfo]

  new iso create(
    prefix: String,
    interceptors:
      (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _prefix = prefix
    _interceptors = interceptors
    _response_interceptors = response_interceptors
    _routes = Array[_RouteDefinition]
    _group_infos = Array[_GroupInfo]

  fun ref get(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.GET, path, factory,
        response_interceptors, interceptors))

  fun ref post(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.POST, path, factory,
        response_interceptors, interceptors))

  fun ref put(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.PUT, path, factory,
        response_interceptors, interceptors))

  fun ref delete(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.DELETE, path, factory,
        response_interceptors, interceptors))

  fun ref patch(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.PATCH, path, factory,
        response_interceptors, interceptors))

  fun ref head(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.HEAD, path, factory,
        response_interceptors, interceptors))

  fun ref options(
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(stallion.OPTIONS, path, factory,
        response_interceptors, interceptors))

  fun ref route(
    method: stallion.Method,
    path: String,
    factory: HandlerFactory,
    interceptors: (Array[RequestInterceptor val] val | None) = None,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None)
  =>
    _routes.push(
      _RouteDefinition(method, path, factory,
        response_interceptors, interceptors))

  fun ref group(inner: RouteGroup iso) =>
    """
    Consume a nested route group, flattening its routes into this group.
    """
    (consume inner)
      .> _collect_group_infos(_group_infos, _prefix)
      .> _flatten_routes_into(_routes, _prefix)

  fun box _flatten_routes_into(
    target: Array[_RouteDefinition] ref,
    outer_prefix: String = "")
  =>
    """
    Flatten routes into target, joining paths with outer prefix.
    Per-route interceptors are passed through unchanged — no concatenation
    with group interceptors. Group interceptors are handled separately.
    """
    let full_prefix = _JoinPath(outer_prefix, _prefix)
    for r in _routes.values() do
      let joined_path = _JoinPath(full_prefix, r.path)
      target.push(
        _RouteDefinition(r.method, joined_path, r.factory,
          r.response_interceptors, r.interceptors))
    end

  fun box _collect_group_infos(
    target: Array[_GroupInfo] ref,
    outer_prefix: String = "")
  =>
    """
    Collect this group's info and any nested group infos into target.
    Prefixes are joined through all nesting levels. Only emits a
    `_GroupInfo` if this group has interceptors.
    """
    let full_prefix = _JoinPath(outer_prefix, _prefix)
    if (_interceptors isnt None) or (_response_interceptors isnt None) then
      target.push(
        _GroupInfo(full_prefix, _interceptors, _response_interceptors))
    end
    for gi in _group_infos.values() do
      let adjusted_prefix = _JoinPath(outer_prefix, gi.prefix)
      target.push(
        _GroupInfo(adjusted_prefix, gi.interceptors,
          gi.response_interceptors))
    end