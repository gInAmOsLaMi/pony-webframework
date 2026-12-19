use "collections"

class val _RouteMatch
  """
  Result of a successful route lookup. Contains the handler factory,
  the pre-computed interceptor chains, and extracted route parameters.
  """
  let factory: HandlerFactory
  let interceptors: (Array[RequestInterceptor val] val | None)
  let response_interceptors: (Array[ResponseInterceptor val] val | None)
  let params: Map[String, String] val

  new val create(
    factory': HandlerFactory,
    interceptors': (Array[RequestInterceptor val] val | None),
    response_interceptors': (Array[ResponseInterceptor val] val | None),
    params': Map[String, String] val)
  =>
    factory = factory'
    interceptors = interceptors'
    response_interceptors = response_interceptors'
    params = params'

class val _RouteMiss
  """
  Result of a failed route lookup. Carries accumulated interceptors from
  the deepest node reached during traversal, so interceptors on group
  prefixes can run on 404 responses.
  """
  let interceptors: (Array[RequestInterceptor val] val | None)
  let response_interceptors: (Array[ResponseInterceptor val] val | None)

  new val create(
    interceptors': (Array[RequestInterceptor val] val | None),
    response_interceptors': (Array[ResponseInterceptor val] val | None))
  =>
    interceptors = interceptors'
    response_interceptors = response_interceptors'

  fun _interceptor_count(): USize =>
    let req_count =
      match interceptors
      | let a: Array[RequestInterceptor val] val => a.size()
      else 0
      end
    let resp_count =
      match response_interceptors
      | let a: Array[ResponseInterceptor val] val => a.size()
      else 0
      end
    req_count + resp_count

class val _MethodNotAllowed
  """
  Result of a lookup where the path exists but no handler matches the
  requested method. Carries the allowed methods list and accumulated
  interceptors — interceptors still run on 405 responses.
  """
  let allowed_methods: Array[String] val
  let interceptors: (Array[RequestInterceptor val] val | None)
  let response_interceptors: (Array[ResponseInterceptor val] val | None)

  new val create(
    allowed_methods': Array[String] val,
    interceptors': (Array[RequestInterceptor val] val | None),
    response_interceptors': (Array[ResponseInterceptor val] val | None))
  =>
    allowed_methods = allowed_methods'
    interceptors = interceptors'
    response_interceptors = response_interceptors'