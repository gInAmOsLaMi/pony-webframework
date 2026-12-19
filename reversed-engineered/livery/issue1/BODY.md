# Bug Report: Quick-Start README Example Does Not Compile

**Repository:** ponylang/livery  
**Severity:** Medium (blocks every first-time user)  
**File:** `README.md`  
**Lines:** 56-63 (with `livery/listener.pony:18-24`)

## Description

The quick-start example in the README does not compile against the current
API. Copying it into a fresh project produces compile errors on the first
try. Three separate problems exist in the same code block: a missing
constructor argument and two wrong type names.

## Affected Code

In `README.md` (quick-start):

    Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
      router.build(), env.err)

But `Listener.create` (`livery/listener.pony:18-24`) takes six parameters:

    new create(
      auth: TCPListenAuth,
      host: String,
      port: String,
      routes: Routes val,
      pub_sub: PubSub tag,
      out: OutStream tag)

The `pub_sub` argument is missing from the example. The example also
references `HtmlTemplate` (the templates package defines `HTMLTemplate`,
`html_template.pony:5`) and `JsonValue` (the `LiveView` interface declares
`payload: json.JSONValue`, `live_view.pony:28`).

## Impact

- **First contact:** every user following the README hits a compile error
  before seeing the library work.
- **API drift:** the doc names types that do not exist, so even fixing the
  argument count still fails.
- **Severity:** Medium — a docs-only bug, but it sits on the single most
  important path of the package (the quick-start).

## Steps to Reproduce

    use "net"
    use "livery"
    use json = "json"
    use templates = "templates"

    class CounterView is LiveView
      let _template: templates.HTMLTemplate val

      new create() ? =>
        _template = templates.HTMLTemplate.parse(
          """
          <div><h1>Count: {{ count }}</h1></div>
          """)?

      fun ref mount(socket: Socket ref) =>
        socket.assign("count", "0")

      fun ref handle_event(event: String val, payload: json.JSONValue,
        socket: Socket ref)
      =>
        None

      fun box render(assigns: Assigns box): String ? =>
        _template.render(assigns.template_values())?

    actor Main
      new create(env: Env) =>
        let router = Router
        router.route("/counter",
          {(): LiveView ref^ ? => CounterView.create()?} val)

        Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
          router.build(), env.err)

Build against unmodified upstream livery (plus mare, lori, templates,
valbytes on the package path), ponyc 0.78.2:

    error: argument not assignable to parameter
      argument type is OutStream tag
      parameter type requires PubSub tag^

## Expected Behavior

The quick-start compiles as written.

## Actual Behavior

Compile error on the `Listener` call; the README type names `HtmlTemplate`
and `JsonValue` do not resolve either.

## Suggested Fix

Update the README block:

    let pub_sub = PubSub

    Listener(TCPListenAuth(env.root), "0.0.0.0", "8081",
      router.build(), pub_sub, env.err)

and rename `HtmlTemplate` → `HTMLTemplate`, `JsonValue` → `json.JSONValue`.
Verified: with exactly these three changes the example compiles and links
cleanly on ponyc 0.78.2 / Linux.

## Environment

- livery version: main branch
- Pony version: 0.78.2
- Platform: Linux x86_64

## Additional Context

This was found during a reverse-engineering exercise where the package was
re-implemented from scratch; the re-implementation was exercised with
live WebSocket round-trips, so the quick-start was rebuilt verbatim first
and failed immediately.
