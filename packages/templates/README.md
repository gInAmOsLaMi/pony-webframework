# templates

Auto-escaping HTML templates for Pony. A template is parsed once from a string or
file and rendered with a values map; variable output is escaped based on its HTML
context (text, attribute, URL, or JavaScript), so user input cannot break out of
its context.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use templates = "templates"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use templates = "templates"
use "files"

actor Main
  new create(env: Env) =>
    try
      let auth = FileAuth(env.root)
      let t = templates.HTMLTemplate.from_file(
        FilePath(auth, "./greeting.html"))?
      let values = templates.TemplateValues
      values.update("name", "world")
      env.out.print(t.render(values)?)
    end
```

A template references variables with `{{ name }}`. Values set with
`TemplateValues.update` are escaped; values set with `TemplateValues.unescaped`
are emitted as-is, for trusted HTML you control.

The `webui` package builds reusable components on top of this one.