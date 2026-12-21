use "net"

// inotify FFI declarations. The shim (watch_shim.c) wraps the Linux inotify
// syscall so the driver never touches a raw syscall or kernel header directly.
use @hot_reload_init[I64]()
use @hot_reload_add_watch[I64](inotify_fd: I64, path: Pointer[U8] tag, mask: U32)
use @hot_reload_rm_watch[I64](inotify_fd: I64, wd: I64)
use @hot_reload_read[I64](inotify_fd: I64, buf: Pointer[None] tag, buf_len: I64)
use @hot_reload_close[I64](inotify_fd: I64)
use @hot_reload_mask_all[U32]()

// ASIO event FFI, so the inotify fd is watched for readability without blocking a
// scheduler thread. Same pattern as the other factory socket drivers.
// pony_asio_event_create is declared by the fork stdlib
// (packages/time/timers.pony) with the app pointer
// removed: (fd, flags, nsec, noisy). Declared here with
// the matching signature so this package can call it;
// the inotify_* decls below are ours only and are left
// untouched.
use @pony_asio_event_create[AsioEventID](
  fd: U32,
  flags: U32,
  nsec: U64,
  noisy: Bool)
use @pony_asio_event_unsubscribe[None](event: AsioEventID)
use @pony_asio_event_destroy[None](event: AsioEventID)

// The size of the buffer read() uses for one inotify read call. inotify events
// are variable-length (a name follows the fixed header); 8 KiB holds many events
// and is generous for a directory watch.
primitive \nodoc\ _EventBufLen
  fun apply(): I64 => 8192

// A filesystem change the watcher detected: the watch descriptor, the event mask,
// and the affected file name (empty for events with no name). The driver maps the
// watch descriptor back to a directory and reports the name to its notify.
class val FileEvent
  let wd: I64
  let mask: U32
  let name: String val

  new val create(wd': I64, mask': U32, name': String val) =>
    wd = wd'
    mask = mask'
    name = name'

// Notified of filesystem changes under a watched directory. implementors decide
// what to do (rebuild, push a browser refresh, patch the DOM).
interface tag WatchNotify
  // A file under the watched directory changed. name is the file name (may be
  // empty for events without a name); mask is the inotify event mask.
  be on_change(name: String val, mask: U32)

// A directory watcher. Owns one nonblocking inotify instance, watches one
// directory, and reports changes through a WatchNotify as they arrive, driven by
// ASIO readability so it never blocks a scheduler thread. One Watcher per watched
// directory; watch several by running several.
actor Watcher is AsioEventNotify
  let _notify: WatchNotify
  var _inotify_fd: I64 = -1
  var _wd: I64 = -1
  var _event: AsioEventID = AsioEvent.none()
  var _monitoring: Bool = false
  var _closed: Bool = false
  // The read buffer, owned for the watcher's life. C writes events into it via
  // .cpointer() (a tag pointer the shim fills); the driver parses the
  // inotify_event layout out of it after each readable edge.
  let _buf: Array[U8] ref = Array[U8].init(0, 8192)

  new create(notify: WatchNotify tag) =>
    _notify = notify

  // Watch directory for changes. on_ready fires once the watch is established;
  // on_failed if the watch cannot be set up. Returns nothing; drive with start().
  be start(directory: String) =>
    let fd = @hot_reload_init()
    if fd < 0 then
      _notify.on_change("", 0)
      return
    end
    _inotify_fd = fd
    let path = directory.cstring()
    let mask = @hot_reload_mask_all()
    let wd = @hot_reload_add_watch(fd, path, mask)
    if wd < 0 then
      @hot_reload_close(fd)
      _inotify_fd = -1
      return
    end
    _wd = wd
    // Register a readable ASIO event so _event_notify fires when an event lands.
    // flags = read (1 << 0); noisy = true (level-triggered, so the event keeps
    // firing while events are pending — inotify is level-triggered); nsec = 0.
    _event = @pony_asio_event_create(_inotify_fd.u32(), AsioEvent.read(), U64(0), true)
    _monitoring = true
    // Drain any events already pending, then wait for more.
    _drain()

  be _event_notify(event: AsioEventID, flags: U32, arg: U32) =>
    if AsioEvent.disposable(flags) then
      // Unsubscribe before destroy: the runtime only frees an event after it
      // was unsubscribed and its last notification received. The call is a
      // no-op for an event that is already unsubscribed, which this one is.
      @pony_asio_event_unsubscribe(event)
      @pony_asio_event_destroy(event)
    elseif (_event is event) and AsioEvent.readable(flags) then
      _drain()
    end

  // Read and dispatch pending events. inotify batches events into one read; parse
  // each inotify_event out of the buffer and report it. The buffer layout per
  // event: int32 wd, uint32 mask, uint32 cookie, uint32 len, char name[len],
  // padded to a 4-byte boundary.
  fun ref _drain() =>
    if _closed or (_inotify_fd < 0) then
      return
    end
    let buf = _buf
    var total = @hot_reload_read(_inotify_fd, buf.cpointer(), _EventBufLen())
    while total > 0 do
      var offset = I64(0)
      while offset < total do
        // Read the fixed 16-byte header: wd (i32), mask (u32), cookie (u32),
        // len (u32).
        let wd = _read_i32(buf, offset)
        let mask = _read_u32(buf, offset + 4)
        let name_len = _read_u32(buf, offset + 12)
        // The name follows the header, NUL-terminated, padded to 4 bytes.
        let name = _read_name(buf, offset + 16, name_len.usize())
        _notify.on_change(name, mask)
        // Advance past the header, the name, and its padding.
        let name_padded = ((name_len.usize() + 3) / 4) * 4
        offset = offset + 16 + name_padded.i64()
      end
      total = @hot_reload_read(_inotify_fd, buf.cpointer(), _EventBufLen())
    end

  fun ref _read_i32(buf: Array[U8] box, offset: I64): I64 =>
    var v: I32 = 0
    var k = USize(0)
    while k < 4 do
      let b =
        try buf(offset.usize() + k)?
        else 0
        end
      v = (v << 8) or b.i32()
      k = k + 1
    end
    v.i64()

  fun ref _read_u32(buf: Array[U8] box, offset: I64): U32 =>
    var v: U32 = 0
    var k = USize(0)
    while k < 4 do
      let b =
        try buf(offset.usize() + k)?
        else 0
        end
      v = (v << 8) or b.u32()
      k = k + 1
    end
    v

  fun ref _read_name(buf: Array[U8] box, offset: I64, name_len: USize): String val =>
    let out = String(name_len)
    var k = USize(0)
    while k < name_len do
      let b =
        try buf(offset.usize() + k)?
        else 0
        end
      if b == 0 then
        // NUL terminator; the name ends here.
        k = name_len
      else
        out.push(b)
        k = k + 1
      end
    end
    // Lift the built string to val so it can sit in the shareable FileEvent. A
    // dev-mode watcher is not a hot path, so the clone is fine.
    recover val out.clone() end

  be stop() =>
    if _closed then
      return
    end
    _closed = true
    if _monitoring then
      _monitoring = false
      // Unsubscribe, don't destroy: the runtime frees an event only after its
      // owner receives the event's last notification, which arrives at
      // _event_notify as a disposable flag and destroys the event there.
      // Destroying earlier is a no-op, and a leaked noisy event keeps the
      // process from ever exiting.
      @pony_asio_event_unsubscribe(_event)
    end
    if _inotify_fd >= 0 then
      if _wd >= 0 then
        @hot_reload_rm_watch(_inotify_fd, _wd)
      end
      @hot_reload_close(_inotify_fd)
      _inotify_fd = -1
    end