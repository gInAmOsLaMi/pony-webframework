use "files"
use "collections"
use stallion = "stallion"

class val ServeFiles
  """
  Serve files from a directory on disk. Structurally matches
  `HandlerFactory` — pass directly to route methods.

  Small files (below the chunk threshold) are served as a single response
  with `Content-Length`. Large files are streamed using chunked transfer
  encoding. HEAD requests are optimized: the handler responds with
  `Content-Type` and `Content-Length` headers without reading the file.

  Responses include caching headers: ETag, Last-Modified, and
  configurable Cache-Control. Conditional requests (If-None-Match,
  If-Modified-Since) are supported per RFC 7232.

  Path traversal is prevented by Pony's `FilePath.from()`, which rejects
  any resolved path that is not a child of the base directory.

  Routes must use `*filepath` as the wildcard parameter name.
  """
  let _root: FilePath
  let _chunk_threshold: USize
  let _cache_control: (String | None)
  let _content_types: ContentTypes

  new val create(
    root: FilePath,
    chunk_threshold: USize = 1024,
    cache_control: (String | None) = "public, max-age=3600",
    content_types: ContentTypes = ContentTypes)
  =>
    _root = root
    _chunk_threshold = chunk_threshold * 1024
    _cache_control = cache_control
    _content_types = content_types

  fun apply(ctx: HandlerContext iso): (HandlerReceiver tag | None) =>
    let request = ctx.request
    let params = ctx.params

    match \exhaustive\ _resolve(request, params)
    | let r: _ServeInline =>
      _do_inline(consume ctx, r)
    | let r: _ServeStream =>
      _do_stream(consume ctx, r)
    end

  fun _do_inline(
    ctx: HandlerContext iso,
    r: _ServeInline)
    : (HandlerReceiver tag | None)
  =>
    let handler = RequestHandler(consume ctx)
    match r.headers
    | let h: stallion.Headers val =>
      handler.respond_with_headers(r.status, h, r.body)
    else
      handler.respond(r.status, r.body)
    end
    None

  fun _do_stream(
    ctx: HandlerContext iso,
    r: _ServeStream)
    : (HandlerReceiver tag | None)
  =>
    let file_result: (File iso | None) =
      try
        recover iso
          let f = File.open(r.resolved)
          if f.errno() isnt FileOK then error end
          f
        end
      else
        None
      end
    match consume file_result
    | let file: File iso =>
      _ServeFilesHandler(
        consume ctx, consume file, r.status, r.headers)
    else
      RequestHandler(consume ctx).respond(
        stallion.StatusInternalServerError,
        "Internal Server Error")
      None
    end

  fun _resolve(
    request: stallion.Request val,
    params: Map[String, String] val)
    : (_ServeInline | _ServeStream)
  =>
    let is_head = request.method is stallion.HEAD

    let filepath =
      try
        params("filepath")?
      else
        return _ServeInline._error(
          stallion.StatusInternalServerError, "Internal Server Error")
      end

    var resolved =
      try
        FilePath.from(_root, filepath)?
      else
        return _ServeInline._error(
          stallion.StatusNotFound, "Not Found")
      end

    var info =
      try
        FileInfo(resolved)?
      else
        return _ServeInline._error(
          stallion.StatusNotFound, "Not Found")
      end

    if info.directory then
      resolved =
        try
          FilePath.from(resolved, "index.html")?
        else
          return _ServeInline._error(
            stallion.StatusNotFound, "Not Found")
        end
      info =
        try
          FileInfo(resolved)?
        else
          return _ServeInline._error(
            stallion.StatusNotFound, "Not Found")
        end
    end

    if not info.file then
      return _ServeInline._error(
        stallion.StatusNotFound, "Not Found")
    end

    let content_type = _content_types(Path.ext(resolved.path))

    (let mod_secs, _) = info.modified_time
    let etag = _ETag(info.inode, info.size, mod_secs)
    let last_modified = _HTTPDate(mod_secs)

    let not_modified =
      match request.headers.get("if-none-match")
      | let inm: String => _ETag.matches(inm, etag)
      else
        match request.headers.get("if-modified-since")
        | let ims: String => ims == last_modified
        else
          false
        end
      end

    if not_modified then
      let headers =
        recover val
          let h = stallion.Headers
            .> set("ETag", etag)
            .> set("Last-Modified", last_modified)
          match _cache_control
          | let cc: String => h .> set("Cache-Control", cc)
          end
          h
        end
      return _ServeInline._with_headers(
        stallion.StatusNotModified, headers, "")
    end

    if is_head then
      let headers =
        recover val
          let h = stallion.Headers
            .> set("Content-Type", content_type)
            .> set("Content-Length", info.size.string())
            .> set("ETag", etag)
            .> set("Last-Modified", last_modified)
          match _cache_control
          | let cc: String => h .> set("Cache-Control", cc)
          end
          h
        end
      return _ServeInline._with_headers(
        stallion.StatusOK, headers, "")
    end

    if info.size < _chunk_threshold then
      let file =
        try
          let f = File.open(resolved)
          if f.errno() isnt FileOK then error end
          f
        else
          return _ServeInline._error(
            stallion.StatusInternalServerError,
            "Internal Server Error")
        end
      let body = file.read(info.size)
      file.dispose()
      let body_size = body.size()
      let headers =
        recover val
          let h = stallion.Headers
            .> set("Content-Type", content_type)
            .> set("Content-Length", body_size.string())
            .> set("ETag", etag)
            .> set("Last-Modified", last_modified)
          match _cache_control
          | let cc: String => h .> set("Cache-Control", cc)
          end
          h
        end
      _ServeInline._with_headers(
        stallion.StatusOK, headers, consume body)
    else
      if request.version is stallion.HTTP10 then
        return _ServeInline._error(
          stallion.StatusHTTPVersionNotSupported,
          "HTTP Version Not Supported")
      end

      let headers =
        recover val
          let h = stallion.Headers
            .> set("Content-Type", content_type)
            .> set("ETag", etag)
            .> set("Last-Modified", last_modified)
          match _cache_control
          | let cc: String => h .> set("Cache-Control", cc)
          end
          h
        end

      _ServeStream(resolved, stallion.StatusOK, headers)
    end

class val _ServeInline
  let status: stallion.Status
  let headers: (stallion.Headers val | None)
  let body: ByteSeq

  new val _error(status': stallion.Status, body': ByteSeq) =>
    status = status'
    headers = None
    body = body'

  new val _with_headers(
    status': stallion.Status,
    headers': stallion.Headers val,
    body': ByteSeq)
  =>
    status = status'
    headers = headers'
    body = body'

class val _ServeStream
  let resolved: FilePath
  let status: stallion.Status
  let headers: stallion.Headers val

  new val create(
    resolved': FilePath,
    status': stallion.Status,
    headers': stallion.Headers val)
  =>
    resolved = resolved'
    status = status'
    headers = headers'