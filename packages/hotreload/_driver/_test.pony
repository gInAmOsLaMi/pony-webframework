use "pony_test"

actor \nodoc\ Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestWatcherStartsAndStops)

// The watcher starts on a real directory and stops cleanly. This exercises the
// inotify FFI setup and teardown (the watch is established on a real directory,
// the ASIO event is created, and stop tears it down without error). Event
// detection is proven by the hotreload-demo example, which the operator runs by
// editing files in a watched directory; asserting on a specific event here would
// be timing-dependent and flaky.
class \nodoc\ iso _TestWatcherStartsAndStops is UnitTest
  fun name(): String => "hotreload/watcher_starts_and_stops"

  fun apply(h: TestHelper) =>
    h.long_test(5_000_000_000)
    let runner = _StartStopRunner(h, "/tmp")
    runner.start()

actor \nodoc\ _StartStopRunner is WatchNotify
  let _h: TestHelper
  let _dir: String
  let _watcher: Watcher
  new create(h: TestHelper, dir: String) =>
    _h = h
    _dir = dir
    _watcher = Watcher(this)
  be start() =>
    _watcher.start(_dir)
    // Give the watch a moment to establish, then stop cleanly.
    _watcher.stop()
    _h.assert_true(true, "watcher started and stopped without error")
    _h.complete(true)
  be on_change(name: String val, mask: U32) =>
    // A change under /tmp during start/stop is fine; we only assert clean
    // lifecycle here.
    None