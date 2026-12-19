use "files"

actor _FileStreamer
  """
  Read a file in chunks and send them to a `_FileTarget`.

  Reads 64 KB chunks using self-directed `_read_next()` messages so the
  Pony scheduler can interleave other actors between reads. When the read
  returns an empty array (EOF), calls `_file_done()` and disposes the file.

  Supports backpressure via `pause()` and `resume()`.
  """
  let _file: File
  let _target: _FileTarget tag
  var _disposed: Bool = false
  var _paused: Bool = false

  new create(file: File iso, target: _FileTarget tag) =>
    _file = consume file
    _target = target
    _read_next()

  be _read_next() =>
    if _disposed then return end
    if _paused then return end
    let chunk = _file.read(65536)
    if chunk.size() > 0 then
      _target._file_chunk(consume chunk)
      _read_next()
    else
      _target._file_done()
      _file.dispose()
    end

  be pause() =>
    _paused = true

  be resume() =>
    if _paused then
      _paused = false
      if not _disposed then
        _read_next()
      end
    end

  be dispose() =>
    if not _disposed then
      _disposed = true
      _file.dispose()
    end