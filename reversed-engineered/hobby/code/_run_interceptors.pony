use stallion = "stallion"

primitive _RunRequestInterceptors
  """
  Run request interceptors in order. Stops on the first `InterceptRespond`.
  Returns the short-circuit response, or `None` if all passed.
  """
  fun apply(
    request: stallion.Request val,
    interceptors: (Array[RequestInterceptor val] val | None))
    : (InterceptRespond | None)
  =>
    match interceptors
    | let ints: Array[RequestInterceptor val] val =>
      var i: USize = 0
      while i < ints.size() do
        try
          match ints(i)?(request)
          | let respond: InterceptRespond => return respond
          end
        else
          _Unreachable()
        end
        i = i + 1
      end
    end
    None

primitive _RunResponseInterceptors
  """
  Run response interceptors in order. All interceptors run — no
  short-circuiting. Each sees the response as modified by previous ones.
  """
  fun apply(
    ctx: ResponseContext ref,
    interceptors: (Array[ResponseInterceptor val] val | None))
  =>
    match interceptors
    | let ints: Array[ResponseInterceptor val] val =>
      var i: USize = 0
      while i < ints.size() do
        try
          ints(i)?(ctx)
        else
          _Unreachable()
        end
        i = i + 1
      end
    end