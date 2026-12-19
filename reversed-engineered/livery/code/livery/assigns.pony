use "collections"
use templates = "templates"

class Assigns
  """
  Key/value store for LiveView state with a single coarse-grained dirty bit.

  Values are `templates.TemplateValue` (plain strings are auto-wrapped). The
  framework reads `changed()` after each handler to decide whether to re-render.

  Semantics worth knowing (matches upstream):
  - `changed()` becomes true on ANY `update`, even if the value is unchanged.
    The dirty bit is write-count-zero/nonzero, not a value comparison. So a
    handler that re-assigns the same value still triggers a re-render pass.
    With split rendering that pass collapses to `_NoChange` (nothing sent), so
    the waste is only the template evaluation, not the wire bytes.
  - Component HTML is kept in a SEPARATE map (`_component_html`), never mixed
    into user assign keys, so a component id can't collide with a user assign.
  - `render_values()` returns a child scope for overlays; the parent's stored
    values are never modified by rendering.
  """
  let _values: templates.TemplateValues ref
  var _dirty: Bool
  let _component_html: Map[String, String val] ref

  new create() =>
    _values = templates.TemplateValues
    _dirty = false
    _component_html = Map[String, String val]

  fun ref update(key: String, value: (String | templates.TemplateValue)) =>
    """
    Set a value and mark the whole store changed.
    """
    _values(key) = value
    _dirty = true

  fun box apply(key: String): templates.TemplateValue ? =>
    """
    Look up a value; raises if missing (callers use `try`).
    """
    _values(key)?

  fun box changed(): Bool =>
    """
    Any assign written since the last `clear_changes()`.
    """
    _dirty

  fun ref clear_changes() =>
    """
    Reset the dirty bit. Called by the framework after a successful render so a
    subsequent no-op handler doesn't re-send.
    """
    _dirty = false

  fun box template_values(): templates.TemplateValues box =>
    """
    The backing values, for `HTMLTemplate.render`/`render_to`. Read-only.
    """
    _values

  fun box component_html(id: String): String val ? =>
    """
    Rendered HTML for a registered component, already escaped by the component's
    own template. Insert as `TemplateValue.unescaped` in the parent. Raises if the
    id is unknown — a view that references a component it unregistered mid-cycle
    must `try` this (see the todo example).
    """
    _component_html(id)?

  fun ref _set_component_html(id: String, html: String val) =>
    """
    Framework-internal: store a component's rendered HTML before parent render.
    """
    _component_html(id) = html

  fun ref _clear_component_html() =>
    """
    Framework-internal: drop all stored component HTML after render, so a
    component unregistered later can't leave stale HTML that a parent would
    accidentally embed.
    """
    _component_html.clear()

  fun box render_values(): templates.TemplateValues =>
    """
    A writable child scope over the current values. Reads fall through to the
    parent; writes here do not touch stored assigns. Use to overlay component
    HTML or computed values onto a render without mutating state — this is what
    keeps render a pure function of state even when it injects markup.
    """
    _values.scope()