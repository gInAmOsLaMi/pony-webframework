# webui-demo — how to create a web UI

A working example of building a web UI with the Pony web framework: reusable
components composed into a page, served by the framework.

## Run it

```sh
cd pony-webframework
./build.sh webui-demo
./build/webui-demo/webui-demo
# open http://localhost:3000/
```

## The three pieces of a webui page

A page is built from three things: a **Component** (a template + props), a
**View** (a layout + a body), and a **server** (which serves the rendered HTML).

### 1. A Component — a template + props

A component is a reusable piece of UI: an HTML template plus the values (props)
it renders with. The template uses `{{ name }}` placeholders; `prop` fills them,
and the output is auto-escaped.

`templates/card.html`:

```html
<div class="card">
  <h2>{{ heading }}</h2>
  <p>{{ content }}</p>
</div>
```

In Pony, build the component and set its props:

```pony
use webui = "webui"
use "files"

let auth = FileAuth(env.root)
let card = webui.Component.from_file(FilePath(auth, "./templates/card.html"))?
  .prop("heading", "Pure Pony")
  .prop("content", "Compiled, actor-safe, no garbage-collection pauses.")
```

`prop` returns a new component (components are immutable), so you can chain
props and reuse the base component. Call `prop` with `.`, not `.>` — it returns a
new value, and `.>` would discard it.

### 2. A View — a layout + a body

A view is the page shell: a layout template plus the body (the composed
components). The layout uses `{{ title }}` and `{{ body }}` placeholders.

`templates/layout.html`:

```html
<!doctype html>
<html>
<head><title>{{ title }}</title></head>
<body>
{{ body }}
</body>
</html>
```

Compose the components into the body, then into the view:

```pony
let c1: String val = card1.render()?
let c2: String val = card2.render()?
let body: String val = c1 + c2

let page = webui.View.from_file(FilePath(auth, "./templates/layout.html"))?
  .prop("title", "My page")
  .body(body)

let html: String val = page.render()?
```

The body is injected as trusted HTML (`unescaped`), so the components' own
output — already escaped — passes through unchanged. User input that goes through
a component's `prop` is escaped by the templates package, so it is safe by
default.

### 3. The server — serve the rendered HTML

Serve the page with `webapp`:

```pony
use webapp = "webapp"

let app = webapp.App(env, "3000")
  .>get("/", {(ctx) =>
    let h = webapp.RequestHandler(consume ctx)
    let headers: webapp.Headers val =
      recover val
        let hd = webapp.Headers
        hd.set("Content-Type", "text/html; charset=utf-8")
        hd
      end
    h.respond_with_headers(webapp.StatusOK, headers, html)
  } val)
app.run(this)
```

## Why this is safe

- **Auto-escaping.** Every `prop` value is escaped by the templates package based
  on its HTML context. A `<script>` in a prop becomes `&lt;script&gt;`, so user
  input cannot break out of its context.
- **Trusted body only.** The view's `body` is injected as trusted HTML, but that
  HTML is the output of your components (already escaped), not raw user input.
- **Immutable components.** `prop` returns a new component, so components can be
  shared and composed without aliasing surprises.

## Going further

- For a dynamic page (data from a database), query with `dbquery` and pass the
  results into component props at request time.
- For a live page (updates without refresh), use `websocket` or the
  `hotreload-server` dev server during development.
- For auth (login pages, protected routes), use `webauth` for sessions and check
  them in a route handler.