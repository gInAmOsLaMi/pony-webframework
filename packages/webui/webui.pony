"""
# aslacview

The component / view layer for the aSLAC full-stack Pony web framework, built on
aslactemplates (auto-escaping HTML templates). A `Component` is a reusable piece
of UI: a template plus the values it renders with. A `View` composes components
into a page (a layout plus a body). This is the "rival Vue.js" building block:
reusable, auto-escaping UI pieces defined in Pony.

```pony
use webui = "webui"
use "files"

actor Main
  new create(env: Env) =>
    let auth = FileAuth(env.root)
    // A component: a template + its values (props).
    let greeting = aslacview.Component.from_file(
      FilePath(auth, "./templates/greeting.html"))?
      .prop("name", "world")
    // A view: a layout + a body component.
    let page = aslacview.View.from_file(
      FilePath(auth, "./templates/layout.html"))?
      .body(greeting.render()?)
    env.out.print(page.render()?)
```

Linux only. No Corral; consume with PONYPATH or `ponyc -p`.

## Design note

A Component is a template plus a values map. `render()` produces the HTML string
(auto-escaped by aslactemplates). `with()` adds a value and returns a NEW
Component (the values map is scoped/persistent, so the original is unchanged —
components are immutable and shareable). A View is a layout template plus a
body; the body is injected into the layout's body placeholder. This mirrors the
component model of Vue/Laravel (a reusable piece with props) without importing
their runtime: the "props" are the values map, and the "component" is a template
plus values.
"""

use "files"
use templates = "templates"

// A reusable UI component: a template plus the values it renders with.
// render() produces the auto-escaped HTML string. with() adds a value (a "prop")
// and returns a new Component; unescaped() adds trusted HTML.
class Component
  let _template: templates.HTMLTemplate
  let _values: templates.TemplateValues

  // Create a component from a parsed template and a values map.
  new create(template: templates.HTMLTemplate, values: templates.TemplateValues) =>
    _template = template
    _values = values

  // Load a component from a template file. Raises if the file cannot be read or
  // the template has syntax errors.
  new from_file(path: FilePath) ? =>
    _template = templates.HTMLTemplate.from_file(path)?
    _values = templates.TemplateValues.create()

  // Add a value (a "prop"). Returns a new Component with the value added (the
  // values map is scoped, so the original is unchanged — components are
  // immutable and shareable).
  fun prop(name: String, value: String): Component ref =>
    let v = _values.scope()
    v.update(name, value)
    Component.create(_template, v)

  // Add an unescaped value (trusted HTML). Use only for content you control;
  // user input must go through with() so it is escaped.
  fun unescaped(name: String, value: String): Component ref =>
    let v = _values.scope()
    v.unescaped(name, value)
    Component(_template, v)

  // Render the component to an auto-escaped HTML string. Raises if a value is
  // missing (the template references a prop that was not set).
  fun render(): String ? =>
    _template.render(_values)?

// A view: a layout template plus a body. The body is injected into the layout's
// body placeholder. render() produces the full page HTML.
class View
  let _layout: templates.HTMLTemplate
  let _values: templates.TemplateValues

  // Create a view from a parsed layout template and a values map.
  new create(layout: templates.HTMLTemplate, values: templates.TemplateValues) =>
    _layout = layout
    _values = values

  // Load a view from a layout template file.
  new from_file(path: FilePath) ? =>
    _layout = templates.HTMLTemplate.from_file(path)?
    _values = templates.TemplateValues

  // Set a layout value (a prop like the page title). Returns a new View.
  fun prop(name: String, value: String): View ref =>
    let v = _values.scope()
    v.update(name, value)
    View(_layout, v)

  // Set the body (injected into the layout's body placeholder as trusted HTML).
  fun body(html: String): View ref =>
    let v = _values.scope()
    v.unescaped("body", html)
    View(_layout, v)

  // Render the view to a full-page HTML string.
  fun render(): String ? =>
    _layout.render(_values)?