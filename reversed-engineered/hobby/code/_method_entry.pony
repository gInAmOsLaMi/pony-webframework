class val _MethodEntry
  """
  A handler factory and its final pre-computed interceptor arrays for a
  specific HTTP method at a path node. Interceptors are accumulated +
  per-route, concatenated at freeze time, so lookup is zero-allocation.
  """
  let factory: HandlerFactory
  let interceptors: (Array[RequestInterceptor val] val | None)
  let response_interceptors: (Array[ResponseInterceptor val] val | None)

  new val create(
    factory': HandlerFactory,
    interceptors': (Array[RequestInterceptor val] val | None),
    response_interceptors': (Array[ResponseInterceptor val] val | None))
  =>
    factory = factory'
    interceptors = interceptors'
    response_interceptors = response_interceptors'