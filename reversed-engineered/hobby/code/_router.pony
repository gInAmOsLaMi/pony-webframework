use "collections"
use stallion = "stallion"


primitive _NormalizePath
  """
  Strip trailing slash (except for root `/`). `/users/` → `/users`,
  `/` → `/`.
  """
  fun apply(path: String): String =>
    try
      if (path.size() > 1) and (path(path.size() - 1)? == '/') then
        return path.trim(0, path.size() - 1)
      end
    else
      _Unreachable()
    end
    path

primitive _SplitSegments
  """
  Split a normalized path into segments. Strips leading `/` and splits
  on `/`, skipping empty segments (normalizes double slashes).
  `/api/users/:id` → `["api", "users", ":id"]`. `/` → `[]`.
  """
  fun apply(path: String): Array[String] val =>
    if path.size() <= 1 then
      return recover val Array[String] end
    end
    recover val
      let segments = Array[String]
      var start: USize = 1
      try
        while start < path.size() do
          var end_pos = start
          while (end_pos < path.size()) and (path(end_pos)? != '/') do
            end_pos = end_pos + 1
          end
          if end_pos > start then
            segments.push(path.trim(start, end_pos))
          end
          start = end_pos + 1
        end
      else
        _Unreachable()
      end
      segments
    end

primitive _JoinRemainingSegments
  """
  Join segments from index `from` onward with `/` separators. Used to
  reconstruct the captured value for wildcard parameters.
  """
  fun apply(
    segments: Array[String] val,
    from: USize,
    size_hint: USize = 0)
    : String
  =>
    if from >= segments.size() then
      return ""
    end
    try
      if (from + 1) == segments.size() then
        return segments(from)?
      end
    else
      _Unreachable()
    end
    recover val
      let s = String(size_hint)
      var i = from
      try
        while i < segments.size() do
          if i > from then s.push('/') end
          s.append(segments(i)?)
          i = i + 1
        end
      else
        _Unreachable()
      end
      s
    end

primitive _JoinPath
  """
  Join a group prefix with a route path. Strips trailing slash from prefix,
  then concatenates with the route path (which starts with `/`).
  """
  fun apply(prefix: String, path: String): String =>
    if prefix.size() == 0 then
      return path
    end
    let trimmed = _TrimTrailingSlash(prefix)
    if trimmed.size() == 0 then
      path
    else
      trimmed + path
    end

primitive _TrimTrailingSlash
  """
  Strip trailing slash from a string (unconditionally).
  """
  fun apply(s: String): String =>
    try
      if (s.size() > 0) and (s(s.size() - 1)? == '/') then
        return s.trim(0, s.size() - 1)
      end
    else
      _Unreachable()
    end
    s

primitive _ConcatInterceptors
  """
  Concatenate two optional interceptor arrays. Returns outer first, then
  inner. When one side is `None`, returns the other (no allocation).
  """
  fun apply(
    outer: (Array[RequestInterceptor val] val | None),
    inner: (Array[RequestInterceptor val] val | None))
    : (Array[RequestInterceptor val] val | None)
  =>
    match (outer, inner)
    | (let o: Array[RequestInterceptor val] val,
       let i: Array[RequestInterceptor val] val) =>
      recover val
        let combined =
          Array[RequestInterceptor val](o.size() + i.size())
        for x in o.values() do combined.push(x) end
        for x in i.values() do combined.push(x) end
        combined
      end
    | (let o: Array[RequestInterceptor val] val, None) => o
    | (None, let i: Array[RequestInterceptor val] val) => i
    else
      None
    end

primitive _ConcatResponseInterceptors
  """
  Concatenate two optional response interceptor arrays.
  """
  fun apply(
    outer: (Array[ResponseInterceptor val] val | None),
    inner: (Array[ResponseInterceptor val] val | None))
    : (Array[ResponseInterceptor val] val | None)
  =>
    match (outer, inner)
    | (let o: Array[ResponseInterceptor val] val,
       let i: Array[ResponseInterceptor val] val) =>
      recover val
        let combined =
          Array[ResponseInterceptor val](o.size() + i.size())
        for x in o.values() do combined.push(x) end
        for x in i.values() do combined.push(x) end
        combined
      end
    | (let o: Array[ResponseInterceptor val] val, None) => o
    | (None, let i: Array[ResponseInterceptor val] val) => i
    else
      None
    end

primitive _EmptyParams
  """
  Empty params array returned at leaf nodes.
  """
  fun apply(): Array[(String, String)] val =>
    recover val Array[(String, String)] end


class ref _BuildNode
  """
  Mutable segment trie node for route construction. Each node represents
  one path segment. Children are keyed by full segment name. Each node
  carries path-level interceptors (from groups/app), method-keyed handler
  entries, and static/param/wildcard children for tree structure.
  """
  var _interceptors: (Array[RequestInterceptor val] val | None) = None
  var _response_interceptors:
    (Array[ResponseInterceptor val] val | None) = None
  var _param_name: String = ""
  embed _children: Map[String, _BuildNode ref] =
    Map[String, _BuildNode ref]
  var _param_child: (_BuildNode ref | None) = None
  embed _method_entries: Map[String, _BuildMethodEntry ref] =
    Map[String, _BuildMethodEntry ref]
  embed _wildcard_entries: Map[String, _BuildMethodEntry ref] =
    Map[String, _BuildMethodEntry ref]
  var _wildcard_name: String = ""

  fun ref _set_interceptors(
    interceptors: (Array[RequestInterceptor val] val | None),
    response_interceptors: (Array[ResponseInterceptor val] val | None))
  =>
    """
    Set path-level interceptors on this node. Overlap detection happens
    earlier in `Application.build()` via `_ValidateGroups`. As
    defense-in-depth, concatenates rather than overwrites.
    """
    _interceptors =
      _ConcatInterceptors(_interceptors, interceptors)
    _response_interceptors =
      _ConcatResponseInterceptors(
        _response_interceptors, response_interceptors)

  fun ref _insert_segments(
    segments: Array[String] val,
    idx: USize,
    method: String,
    factory: HandlerFactory,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None),
    interceptors: (Array[RequestInterceptor val] val | None),
    errors: Array[String] ref)
  =>
    """
    Insert a route by walking the segment array. Validates param/wildcard
    names and accumulates errors for `first_error()` reporting.
    """
    if idx >= segments.size() then
      _method_entries(method) =
        _BuildMethodEntry(factory, interceptors, response_interceptors)
      return
    end

    let segment =
      try segments(idx)? else _Unreachable(); return end
    let first =
      try segment(0)? else _Unreachable(); return end

    if first == ':' then
      let name = segment.trim(1)
      if name.size() == 0 then
        errors.push(
          "Empty param name ':' is not allowed — use ':name'.")
        return
      end
      let child =
        match _param_child
        | let existing: _BuildNode ref => existing
        else
          let c: _BuildNode ref = _BuildNode
          _param_child = c
          c
        end
      if (child._param_name.size() > 0) and (child._param_name != name) then
        errors.push(
          "Conflicting param names at the same position: ':" +
          child._param_name + "' vs ':" + name + "'.")
      end
      child._param_name = name
      child._insert_segments(
        segments, idx + 1, method, factory,
        response_interceptors, interceptors, errors)
    elseif first == '*' then
      let name = segment.trim(1)
      if name.size() == 0 then
        errors.push(
          "Empty wildcard name '*' is not allowed — use '*name'.")
        return
      end
      if (idx + 1) < segments.size() then
        errors.push(
          "Segments after wildcard '*" + name +
          "' are not allowed — wildcards capture the remainder.")
        return
      end
      _wildcard_entries(method) =
        _BuildMethodEntry(factory, interceptors, response_interceptors)
      if (_wildcard_name.size() > 0) and (_wildcard_name != name) then
        errors.push(
          "Conflicting wildcard names at the same position: '*" +
          _wildcard_name + "' vs '*" + name + "'.")
      end
      _wildcard_name = name
    else
      let child =
        try _children(segment)?
        else
          let c: _BuildNode ref = _BuildNode
          _children(segment) = c
          c
        end
      child._insert_segments(
        segments, idx + 1, method, factory,
        response_interceptors, interceptors, errors)
    end

  fun ref _ensure_path(
    segments: Array[String] val,
    idx: USize,
    interceptors: (Array[RequestInterceptor val] val | None),
    response_interceptors:
      (Array[ResponseInterceptor val] val | None))
  =>
    """
    Traverse or create nodes to reach the given path and set interceptors.
    Used for group-level and app-level interceptor registration.
    """
    if idx >= segments.size() then
      _set_interceptors(interceptors, response_interceptors)
      return
    end
    let segment =
      try segments(idx)? else _Unreachable(); return end
    let child =
      try _children(segment)?
      else
        let c: _BuildNode ref = _BuildNode
        _children(segment) = c
        c
      end
    child._ensure_path(
      segments, idx + 1, interceptors, response_interceptors)

  fun box freeze(
    accumulated_interceptors:
      (Array[RequestInterceptor val] val | None),
    accumulated_response_interceptors:
      (Array[ResponseInterceptor val] val | None))
    : _TreeNode val
  =>
    """
    Create an immutable deep copy of this node tree. Pre-computes
    accumulated interceptor arrays from root to each node. Per-route
    interceptors are concatenated with accumulated path interceptors at
    freeze time, so lookup is zero-allocation.
    """
    let new_accumulated =
      _ConcatInterceptors(accumulated_interceptors, _interceptors)
    let new_accumulated_response =
      _ConcatResponseInterceptors(
        accumulated_response_interceptors, _response_interceptors)

    let frozen_children: Map[String, _TreeNode val] iso =
      recover iso Map[String, _TreeNode val] end
    for (key, child) in _children.pairs() do
      frozen_children(key) =
        child.freeze(new_accumulated, new_accumulated_response)
    end

    let frozen_param: (_TreeNode val | None) =
      match _param_child
      | let child: _BuildNode box =>
        child.freeze(new_accumulated, new_accumulated_response)
      else
        None
      end

    let frozen_method_entries: Map[String, _MethodEntry val] iso =
      recover iso Map[String, _MethodEntry val] end
    for (method, entry) in _method_entries.pairs() do
      frozen_method_entries(method) =
        _MethodEntry(
          entry.factory,
          _ConcatInterceptors(new_accumulated, entry.interceptors),
          _ConcatResponseInterceptors(
            new_accumulated_response, entry.response_interceptors))
    end

    let frozen_wildcard_entries: Map[String, _MethodEntry val] iso =
      recover iso Map[String, _MethodEntry val] end
    for (method, entry) in _wildcard_entries.pairs() do
      frozen_wildcard_entries(method) =
        _MethodEntry(
          entry.factory,
          _ConcatInterceptors(new_accumulated, entry.interceptors),
          _ConcatResponseInterceptors(
            new_accumulated_response, entry.response_interceptors))
    end

    _TreeNode._create(
      new_accumulated,
      new_accumulated_response,
      _param_name,
      consume frozen_children,
      frozen_param,
      consume frozen_method_entries,
      consume frozen_wildcard_entries,
      _wildcard_name)

class ref _BuildMethodEntry
  """
  Mutable method entry during tree construction.
  """
  let factory: HandlerFactory
  let interceptors: (Array[RequestInterceptor val] val | None)
  let response_interceptors: (Array[ResponseInterceptor val] val | None)

  new ref create(
    factory': HandlerFactory,
    interceptors': (Array[RequestInterceptor val] val | None),
    response_interceptors':
      (Array[ResponseInterceptor val] val | None))
  =>
    factory = factory'
    interceptors = interceptors'
    response_interceptors = response_interceptors'


class val _TreeNode
  """
  Immutable segment trie node for route lookup. Produced by freezing a
  `_BuildNode`. Stores pre-computed accumulated interceptors from root
  through this node. Method entries store final interceptor arrays
  (accumulated + per-route, concatenated at freeze time). Lookup is
  zero-allocation for both hits and misses.
  """
  let _accumulated_interceptors:
    (Array[RequestInterceptor val] val | None)
  let _accumulated_response_interceptors:
    (Array[ResponseInterceptor val] val | None)
  let _param_name: String
  let _children: Map[String, _TreeNode val] val
  let _param_child: (_TreeNode val | None)
  let _method_entries: Map[String, _MethodEntry val] val
  let _wildcard_entries: Map[String, _MethodEntry val] val
  let _wildcard_name: String

  new val _create(
    accumulated_interceptors':
      (Array[RequestInterceptor val] val | None),
    accumulated_response_interceptors':
      (Array[ResponseInterceptor val] val | None),
    param_name: String,
    children: Map[String, _TreeNode val] iso,
    param_child: (_TreeNode val | None),
    method_entries: Map[String, _MethodEntry val] iso,
    wildcard_entries: Map[String, _MethodEntry val] iso,
    wildcard_name: String)
  =>
    _accumulated_interceptors = accumulated_interceptors'
    _accumulated_response_interceptors = accumulated_response_interceptors'
    _param_name = param_name
    _children = consume children
    _param_child = param_child
    _method_entries = consume method_entries
    _wildcard_entries = consume wildcard_entries
    _wildcard_name = wildcard_name

  fun lookup(
    segments: Array[String] val,
    method_key: String,
    is_head: Bool,
    path_size: USize)
    : (_RouteMatch | _RouteMiss | _MethodNotAllowed)
  =>
    """
    Find a matching route for the given path and method.
    """
    match \exhaustive\ _lookup(
      segments, 0, method_key, is_head, path_size)
    | (let entry: _MethodEntry val,
       let p: Array[(String, String)] val) =>
      let frozen: Map[String, String] val =
        recover val
          let m = Map[String, String]
          for (k, v) in p.values() do m(k) = v end
          m
        end
      _RouteMatch(entry.factory, entry.interceptors,
        entry.response_interceptors, frozen)
    | let miss: _RouteMiss => miss
    | let na: _MethodNotAllowed => na
    end

  fun _lookup(
    segments: Array[String] val,
    idx: USize,
    method_key: String,
    is_head: Bool,
    path_size: USize)
    : ((_MethodEntry val, Array[(String, String)] val) |
      _RouteMiss | _MethodNotAllowed)
  =>
    """
    Recursive lookup. Tries branches in priority order: static > param >
    wildcard. A match from any branch returns immediately. Misses and
    method-not-allowed are saved — decide 404 vs 405 only after all
    branches are exhausted.

    Params are built bottom-up: leaf returns empty array, each param level
    prepends its parameter to the child's result.
    """
    if idx >= segments.size() then
      match _resolve_or_405(method_key, is_head, _method_entries)
      | let entry: _MethodEntry val =>
        return (entry, _EmptyParams())
      | let na: _MethodNotAllowed => return na
      end
      return _RouteMiss(_accumulated_interceptors,
        _accumulated_response_interceptors)
    end

    var deepest_miss: (_RouteMiss | None) = None
    var method_not_allowed: (_MethodNotAllowed | None) = None
    var merged_methods: Array[String] iso =
      recover iso Array[String] end

    // Try static children first (highest priority)
    try
      let segment = segments(idx)?
      try
        let child = _children(segment)?
        match \exhaustive\ child._lookup(
          segments, idx + 1, method_key, is_head, path_size)
        | (let entry: _MethodEntry val,
           let p: Array[(String, String)] val) =>
          return (entry, p)
        | let na: _MethodNotAllowed =>
          if method_not_allowed is None then
            method_not_allowed = na
          end
          for m in na.allowed_methods.values() do
            if not merged_methods.contains(m, {(l, r) => l == r }) then
              merged_methods.push(m)
            end
          end
        | let miss: _RouteMiss => deepest_miss = miss
        end
      end
    else
      _Unreachable()
    end

    // Try parameter child (second priority)
    match _param_child
    | let child: _TreeNode val =>
      try
        let segment = segments(idx)?
        if segment.size() > 0 then
          match \exhaustive\ child._lookup(
            segments, idx + 1, method_key, is_head, path_size)
          | (let entry: _MethodEntry val,
             let child_params: Array[(String, String)] val) =>
            let with_param: Array[(String, String)] val =
              recover val
                let a = Array[(String, String)]
                a.push((child._param_name, segment))
                for (k, v) in child_params.values() do a.push((k, v)) end
                a
              end
            return (entry, with_param)
          | let na: _MethodNotAllowed =>
            if method_not_allowed is None then
              method_not_allowed = na
            end
            for m in na.allowed_methods.values() do
              if not merged_methods.contains(m, {(l, r) => l == r }) then
                merged_methods.push(m)
              end
            end
          | let miss: _RouteMiss =>
            match deepest_miss
            | let prev: _RouteMiss =>
              if miss._interceptor_count() > prev._interceptor_count() then
                deepest_miss = miss
              end
            else
              deepest_miss = miss
            end
          end
        end
      else
        _Unreachable()
      end
    end

    // Try wildcard (lowest priority)
    match _resolve_or_405(method_key, is_head, _wildcard_entries)
    | let entry: _MethodEntry val =>
      let remainder = _JoinRemainingSegments(segments, idx, path_size)
      let wildcard_params: Array[(String, String)] val =
        recover val
          Array[(String, String)]
            .> push((_wildcard_name, remainder))
        end
      return (entry, wildcard_params)
    | let na: _MethodNotAllowed =>
      if method_not_allowed is None then
        method_not_allowed = na
      end
      for m in na.allowed_methods.values() do
        if not merged_methods.contains(m, {(l, r) => l == r }) then
          merged_methods.push(m)
        end
      end
    end

    // All branches exhausted. 405 > deepest miss > fresh miss.
    match method_not_allowed
    | let na: _MethodNotAllowed =>
      if merged_methods.size() > na.allowed_methods.size() then
        return _MethodNotAllowed(
          consume merged_methods, na.interceptors,
          na.response_interceptors)
      else
        return na
      end
    end

    match deepest_miss
    | let miss: _RouteMiss => miss
    else
      _RouteMiss(_accumulated_interceptors,
        _accumulated_response_interceptors)
    end

  fun _resolve_or_405(
    method_key: String,
    is_head: Bool,
    entries: Map[String, _MethodEntry val] val)
    : (_MethodEntry val | _MethodNotAllowed | None)
  =>
    """
    Try to resolve a method entry. Returns entry on match,
    `_MethodNotAllowed` if entries exist but not for this method
    (with HEAD→GET fallback for HEAD requests), or `None` if empty.
    """
    try
      return entries(method_key)?
    end
    if is_head then
      try
        return entries("GET")?
      end
    end
    if entries.size() > 0 then
      let allowed: Array[String] val =
        recover val
          let methods = Array[String]
          var has_get = false
          for k in entries.keys() do
            methods.push(k)
            if k == "GET" then has_get = true end
          end
          if has_get then
            var has_head = false
            for m in methods.values() do
              if m == "HEAD" then
                has_head = true; break
              end
            end
            if not has_head then methods.push("HEAD") end
          end
          methods
        end
      _MethodNotAllowed(
        allowed, _accumulated_interceptors,
        _accumulated_response_interceptors)
    else
      None
    end


class ref _RouterBuilder
  """
  Mutable builder for constructing a `_Router`. Accumulates route
  definitions and group interceptors into a shared path tree, then
  freezes into an immutable router via `build()`. Configuration errors
  are accumulated in `_errors` and available via `first_error()`.
  """
  var _root: _BuildNode ref
  embed _errors: Array[String]

  new create() =>
    _root = _BuildNode
    _errors = Array[String]

  fun ref add(
    method: stallion.Method,
    path: String,
    factory: HandlerFactory,
    response_interceptors:
      (Array[ResponseInterceptor val] val | None) = None,
    interceptors: (Array[RequestInterceptor val] val | None) = None)
  =>
    """
    Register a route handler for a specific method and path. Per-route
    interceptors are stored in the method entry at the leaf node.
    """
    let normalized = _NormalizePath(path)
    let method_key: String val = method.string()
    let segments = _SplitSegments(normalized)
    _root._insert_segments(
      segments, 0, method_key, factory,
      response_interceptors, interceptors, _errors)

  fun ref add_interceptors(
    path: String,
    interceptors: (Array[RequestInterceptor val] val | None),
    response_interceptors:
      (Array[ResponseInterceptor val] val | None))
  =>
    """
    Register path-level interceptors on a tree node. Used for app-level
    interceptors (root, path `""`) and group-level interceptors (on the
    group prefix node).
    """
    if (interceptors is None) and (response_interceptors is None) then
      return
    end
    if path.size() == 0 then
      _root._set_interceptors(interceptors, response_interceptors)
      return
    end
    let normalized = _NormalizePath(path)
    let segments = _SplitSegments(normalized)
    _root._ensure_path(segments, 0, interceptors, response_interceptors)

  fun ref build(): _Router val =>
    """
    Freeze the builder into an immutable router.
    """
    _Router._create(_root.freeze(None, None))

  fun box first_error(): (ConfigError | None) =>
    """
    Return the first configuration error, or `None` if no errors.
    """
    if _errors.size() > 0 then
      try
        ConfigError(_errors(0)?)
      else
        _Unreachable()
        ConfigError("")
      end
    else
      None
    end

class val _Router
  """
  Immutable segment trie router with a single shared path tree.
  Handlers are keyed by HTTP method at leaf nodes. Interceptors live on
  shared path nodes and are method-independent.
  """
  let _root: _TreeNode val

  new val _create(root: _TreeNode val) =>
    _root = root

  fun lookup(method: stallion.Method, path: String):
    (_RouteMatch | _RouteMiss | _MethodNotAllowed)
  =>
    """
    Look up a route for the given method and path. HEAD requests fall
    back to GET if no explicit HEAD handler exists.
    """
    let normalized = _NormalizePath(path)
    let method_key: String val = method.string()
    let is_head = method is stallion.HEAD
    let segments = _SplitSegments(normalized)
    _root.lookup(segments, method_key, is_head, normalized.size())