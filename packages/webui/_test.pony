use "pony_test"
use "files"

// Tests for aslacview: a Component renders its template with props (auto-
// escaped), and a View injects a body into a layout. The templates are loaded
// from assets/ (relative to the package directory, which is the test CWD).

actor \nodoc\ Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestComponentRendersProp)
    test(_TestComponentEscapesProp)
    test(_TestViewInjectsBody)

// A component renders its template with a prop substituted.
class \nodoc\ iso _TestComponentRendersProp is UnitTest
  fun name(): String => "aslacview/component_renders_prop"

  fun apply(h: TestHelper) =>
    try
      let auth = FileAuth(h.env.root)
      let c = Component.from_file(FilePath(auth, "assets/greeting.html"))?
        .prop("name", "world")
      let html = c.render()?
      h.assert_true(html.contains("Hello, world!"), "prop substituted: " + html)
      h.complete(true)
    else
      h.fail("component render raised")
      h.complete(false)
    end

// A component escapes a prop (XSS protection): a <script> in a prop is escaped.
class \nodoc\ iso _TestComponentEscapesProp is UnitTest
  fun name(): String => "aslacview/component_escapes_prop"

  fun apply(h: TestHelper) =>
    try
      let auth = FileAuth(h.env.root)
      let c = Component.from_file(FilePath(auth, "assets/greeting.html"))?
        .prop("name", "<script>alert(1)</script>")
      let html = c.render()?
      // The raw <script> must NOT appear; it must be escaped.
      h.assert_false(html.contains("<script>"), "prop is escaped (no raw <script>)")
      h.assert_true(html.contains("&lt;") or html.contains("&#"), "prop escaped to entities")
      h.complete(true)
    else
      h.fail("component render raised")
      h.complete(false)
    end

// A view injects a body into a layout.
class \nodoc\ iso _TestViewInjectsBody is UnitTest
  fun name(): String => "aslacview/view_injects_body"

  fun apply(h: TestHelper) =>
    try
      let auth = FileAuth(h.env.root)
      let v = View.from_file(FilePath(auth, "assets/layout.html"))?
        .body("<p>content</p>")
      let html = v.render()?
      h.assert_true(html.contains("<!doctype html>"), "layout rendered")
      h.assert_true(html.contains("<p>content</p>"), "body injected")
      h.complete(true)
    else
      h.fail("view render raised")
      h.complete(false)
    end