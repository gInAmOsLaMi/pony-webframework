use "collections"
use "files"

// Template values, context, and the main Template/HTMLTemplate classes.

class box TemplateValue
  """
  A value that can be used in a template. Either a single value or a
  sequence of values.

  When used with `HTMLTemplate`, values are automatically escaped based on
  their HTML context. To bypass escaping for trusted content, use the
  `unescaped` constructor instead of `create`.
  """
  let _data: (String | Seq[TemplateValue] box)
  let _properties: Map[String, TemplateValue] box
  let _renderable: RenderableValue

  new create(
    value: (String | Seq[TemplateValue] box),
    properties: Map[String, TemplateValue] box = Map[String, TemplateValue]
  ) =>
    _data = value
    _properties = properties
    _renderable = _HTMLEscapingRenderer

  new unescaped(
    value: (String | Seq[TemplateValue] box),
    properties: Map[String, TemplateValue] box = Map[String, TemplateValue]
  ) =>
    """
    Create a value that bypasses HTML auto-escaping in `HTMLTemplate`.
    The content is inserted as-is, without context-aware escaping. Use this
    only for content you trust (e.g., pre-sanitized HTML fragments).

    Has no effect when used with plain `Template`, which does not escape.

    Note: the unescaped annotation applies only to direct variable
    substitution (`{{ name }}`). When a value passes through a filter pipe
    (`{{ name | upper }}`), the result is always escaped -- filters could
    introduce unsafe content.
    """
    _data = value
    _properties = properties
    _renderable = _NoEscapeRenderer

  fun box apply(name: String): TemplateValue box ? => _properties(name)?

  fun box string(): String ? => _data as String

  fun box renderable(): RenderableValue =>
    """
    The rendering strategy for this value. `HTMLTemplate` calls this to
    determine how to escape the value based on HTML context.
    """
    _renderable

  fun values(): Iterator[TemplateValue] =>
    match _data
    | let seq: Seq[TemplateValue] box => seq.values()
    else Array[TemplateValue].values()
    end

  fun box _is_truthy(): Bool =>
    match \exhaustive\ _data
    | let _: String => true
    | let seq: Seq[TemplateValue] box => seq.values().has_next()
    end

  // Convenience constructors for main.pony
  new create_simple(value: (String | Seq[TemplateValue] box)) =>
    _data = value
    _properties = Map[String, TemplateValue]
    _renderable = _HTMLEscapingRenderer

  new unescaped_simple(value: (String | Seq[TemplateValue] box)) =>
    _data = value
    _properties = Map[String, TemplateValue]
    _renderable = _NoEscapeRenderer


class TemplateValues
  """
  A scoped key-value store for template rendering. Values are stored as
  `TemplateValue` entries and looked up by name. Lookups check the local
  scope first, then walk up the parent chain.

  Use `scope()` to create a writable child that inherits all values from
  this set without copying. Use `update()` and `unescaped()` to add values.
  """
  let _parent: (TemplateValues box | None)
  var _values: Map[String, TemplateValue] = Map[String, TemplateValue]

  new _create(
    parent: TemplateValues box,
    values: Map[String, TemplateValue]
  ) =>
    _parent = parent
    _values = values

  new create() =>
    _parent = None

  fun box apply(name: String): TemplateValue box ? =>
    try _values(name)?
    else
      match \exhaustive\ _parent
      | let parent: TemplateValues box => parent(name)?
      | None => error
      end
    end

  fun box _lookup(prop: _PropNode): TemplateValue ? =>
    var value = this(prop.name)?
    for name in prop.props.values() do
      value = value(name)?
    end

    value

  fun ref update(name: String, value: (String | TemplateValue)) =>
    """
    Store a value under the given name. String values are wrapped in a
    `TemplateValue` automatically. This is also the target of Pony's
    sugar for `values("key") = "value"`.
    """
    _values(name) =
      match \exhaustive\ value
      | let string: String => TemplateValue(string)
      | let template_value: TemplateValue => template_value
      end

  fun ref unescaped(name: String, value: String) =>
    """
    Store a string value that bypasses HTML auto-escaping in `HTMLTemplate`.
    See `TemplateValue.unescaped` for details. For structured values (with
    properties or sequences), use `TemplateValue.unescaped()` directly and
    pass the result to `update()`.
    """
    _values(name) = TemplateValue.unescaped(value)

  fun box scope(): TemplateValues =>
    """
    Create an empty writable child scope backed by this value set as a
    read-only parent. Writes go to the child; lookups that miss in the
    child fall through to the parent.
    """
    TemplateValues._create(this, Map[String, TemplateValue])

  fun box _override(name: String, value: TemplateValue): TemplateValues =>
    let values = Map[String, TemplateValue]
    values(name) = value
    TemplateValues._create(this, values)


class TemplateContext
  """
  Configuration for template parsing. Provides named filters that can be
  applied to values via `{{ value | filter }}`, and named partials that can
  be inlined via `{{ include "name" }}` or used as base templates for
  inheritance via `{{ extends "name" }}`.

  Seven built-in filters are always available: `upper`, `lower`, `trim`,
  `capitalize`, `title`, `default`, and `replace`. User-supplied filters
  with the same name override the built-in.
  """
  let filters: Map[String, AnyFilter] box
  let partials: Map[String, String] box

  new val create(
    filters': Map[String, AnyFilter] val =
      recover Map[String, AnyFilter] end,
    partials': Map[String, String] val =
      recover Map[String, String] end
  ) =>
    let merged = recover iso Map[String, AnyFilter] end
    merged("upper") = Upper
    merged("lower") = Lower
    merged("trim") = Trim
    merged("capitalize") = Capitalize
    merged("title") = Title
    merged("default") = Default
    merged("replace") = Replace
    for (k, v) in filters'.pairs() do
      merged(k) = v
    end
    filters = consume merged
    partials = partials'


class val Template
  """
  A text-based template engine with no escaping. Values are rendered as-is,
  suitable for plain text, configuration files, or contexts where HTML safety
  is not a concern.
  """
  let _parts: Array[_Part] box

  new val parse(
    source: String,
    ctx: TemplateContext val = TemplateContext()
  ) ? =>
    _parts = _ParserCommon.parse_template(source, ctx)?

  new val from_file(
    path: FilePath,
    ctx: TemplateContext val = TemplateContext()
  ) ? =>
    let chunk_size: USize = 1024 * 1024 * 1
    match OpenFile(path)
    | let file: File =>
      var data = ""
      while file.errno() is FileOK do
        let chunk = file.read_string(chunk_size)
        data = data + consume chunk
      end
      _parts = _ParserCommon.parse_template(data, ctx)?
    else error
    end

  fun render(values: TemplateValues box): String ? =>
    """
    Render the template with the given values and return the result as a
    single string.
    """
    let sink: _StringSink ref = _StringSink
    let escaper: _IdentityEscaper ref = _IdentityEscaper
    _TemplateWalk.walk(_parts, values, sink, escaper)?
    sink.result()

  fun render_to(sink: TemplateSink ref, values: TemplateValues box) ? =>
    """
    Walk the template and drive the given sink with alternating `literal` and
    `dynamic_value` calls. Values are not escaped -- they pass through as-is.
    See `TemplateSink` for the interleaving guarantee.
    """
    let escaper: _IdentityEscaper ref = _IdentityEscaper
    _TemplateWalk.walk(_parts, values, sink, escaper)?

  fun render_split(
    values: TemplateValues box
  ): (Array[String] val, Array[String] val) ? =>
    """
    Render the template and return the static literal segments and dynamic
    value segments as separate arrays. For N dynamic insertions, the statics
    array has N+1 entries. Concatenating `statics(0) + dynamics(0) +
    statics(1) + dynamics(1) + ... + statics(N)` produces the same result
    as `render()`.
    """
    let sink: _SplitSink ref = _SplitSink
    let escaper: _IdentityEscaper ref = _IdentityEscaper
    _TemplateWalk.walk(_parts, values, sink, escaper)?
    sink.result()