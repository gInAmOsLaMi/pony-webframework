# webui

Reusable UI components and page layouts for the Pony web framework, built on the
`templates` package. A `Component` is a template plus the values (props) it
renders with; a `View` composes components into a page (a layout plus a body).

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use webui = "webui"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use webui = "webui"
use "files"

actor Main
  new create(env: Env) =>
    try
      let auth = FileAuth(env.root)
      let greeting = webui.Component.from_file(
        FilePath(auth, "./greeting.html"))?
        .prop("name", "world")
      let page = webui.View.from_file(
        FilePath(auth, "./layout.html"))?
        .body(greeting.render()?)
      env.out.print(page.render()?)
    end
```

`prop` adds an escaped value; `unescaped` adds trusted HTML. A component is
immutable: `prop` returns a new component, so components can be shared and
composed. Output is auto-escaped by the `templates` package, so user input passed
through `prop` is safe by default.

Note: call `prop` and `body` with `.`, not `.>`. They return a new value; the
`.>` chaining operator discards the return value and returns the receiver instead.