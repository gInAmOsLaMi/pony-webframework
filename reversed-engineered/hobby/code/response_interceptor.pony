use stallion = "stallion"

interface val ResponseInterceptor
  """
  Synchronous response interceptor that runs after the handler responds
  but before the response goes to the wire.

  All registered interceptors run in registration order — there is no
  short-circuiting. Each interceptor sees the response as modified by
  previous interceptors.

  Interceptors are `val` and must be stateless or capture only immutable
  configuration. They run synchronously in the connection actor, so do
  only cheap work. Expensive or async work belongs in the handler.

  For streaming responses, mutations (`set_status()`, `set_header()`,
  `add_header()`, `set_body()`) are silently ignored — headers and status
  are already on the wire. Check `ctx.is_streaming()` to branch.
  """
  fun apply(ctx: ResponseContext ref)