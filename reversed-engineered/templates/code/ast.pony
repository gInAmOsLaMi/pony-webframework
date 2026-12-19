use "collections"

// Abstract Syntax Tree nodes for the template engine.
// The AST represents a parsed template as a tree of parts. The top-level
// parts array is a flat sequence of literals and dynamic nodes. Control
// flow nodes (If, IfNot, Loop) contain nested parts arrays for their
// bodies. Block nodes are transparent at render time (their literals merge
// with surroundings) but provide named override points for inheritance.

primitive _EndNode
primitive _ElseNode

class box _ElseIfNode
  let value: _PropNode

  new box create(value': _PropNode) =>
    value = value'

class box _PropNode
  """
  A property reference: `name` or `name.prop.prop`.
  """
  let name: String
  let props: Array[String]

  new box create(name': String, props': Array[String]) =>
    name = name'
    props = props'

type _FilterArgValue is (_PropNode | String)

class box _FilterStep
  """
  One step in a pipe chain: a filter name and its arguments (excluding
  the piped input).
  """
  let name: String
  let args: Array[_FilterArgValue] box

  new box create(name': String, args': Array[_FilterArgValue] box) =>
    name = name'
    args = args'

class box _PipeNode
  """
  A pipe expression: a source value followed by one or more filter steps.
  The source is either a property reference or a string literal.
  """
  let source: (_PropNode | String)
  let filters: Array[_FilterStep] box

  new box create(
    source': (_PropNode | String),
    filters': Array[_FilterStep] box
  ) =>
    source = source'
    filters = filters'

class box _IfNode
  let value: _PropNode

  new box create(value': _PropNode) =>
    value = value'

class box _IfNotNode
  let value: _PropNode

  new box create(value': _PropNode) =>
    value = value'

class box _LoopNode
  let target: String
  let source: _PropNode

  new box create(target': String, source': _PropNode) =>
    target = target'
    source = source'

class box _IncludeNode
  let name: String

  new box create(name': String) =>
    name = name'

class box _ExtendsNode
  let name: String

  new box create(name': String) =>
    name = name'

class box _BlockNode
  let name: String

  new box create(name': String) =>
    name = name'

type _StmtNode is
  ( _EndNode | _ElseNode | _ElseIfNode
  | _PropNode | _PipeNode | _IfNode | _IfNotNode
  | _LoopNode | _IncludeNode | _ExtendsNode | _BlockNode )


// ===== RESOLVED AST (post-parse, pre-render) =====

// A resolved filter argument: either a string literal or a property reference.
type _ResolvedArg is (String | _PropNode)

class _Pipe
  """
  A fully resolved pipe expression ready for rendering. The source --
  either a property reference or a string literal -- is piped through each
  filter in order. Each filter has been validated at parse time for
  existence and correct arity.
  """
  let source: (_PropNode | String)
  let filters: Array[(AnyFilter, Array[_ResolvedArg] box)] box

  new box create(
    source': (_PropNode | String),
    filters': Array[(AnyFilter, Array[_ResolvedArg] box)] box
  ) =>
    source = source'
    filters = filters'


class _If
  let value: _PropNode
  let body: Array[_Part] box
  let else_body: (Array[_Part] box | None)

  new box create(
    value': _PropNode,
    body': Array[_Part] box,
    else_body': (Array[_Part] box | None) = None
  ) =>
    value = value'
    body = body'
    else_body = else_body'


class box _IfElse
  """
  Marker on the open-block stack indicating an `if` block that has
  transitioned to its `else` branch. Stores the original condition and
  if-body so they can be assembled into the final `_If` node when `end`
  is encountered.
  """
  let value: _PropNode
  let if_body: Array[_Part] box

  new box create(value': _PropNode, if_body': Array[_Part] box) =>
    value = value'
    if_body = if_body'


class box _IfNotElse
  """
  Marker on the open-block stack indicating an `ifnot` block that has
  transitioned to its `else` branch. Stores the original condition and
  if-body so they can be assembled into the final `_IfNot` node when
  `end` is encountered.
  """
  let value: _PropNode
  let if_body: Array[_Part] box

  new box create(value': _PropNode, if_body': Array[_Part] box) =>
    value = value'
    if_body = if_body'


class _IfNot
  let value: _PropNode
  let body: Array[_Part] box
  let else_body: (Array[_Part] box | None)

  new box create(
    value': _PropNode,
    body': Array[_Part] box,
    else_body': (Array[_Part] box | None) = None
  ) =>
    value = value'
    body = body'
    else_body = else_body'


class _Loop
  let target: String
  let source: _PropNode
  let body: Array[_Part] box

  new box create(
    target': String,
    source': _PropNode,
    body': Array[_Part] box
  ) =>
    target = target'
    source = source'
    body = body'


class _Block
  let name: String
  let body: Array[_Part] box

  new box create(name': String, body': Array[_Part] box) =>
    name = name'
    body = body'


primitive _Literal
primitive _RegularBlock
primitive _CommentBlock
primitive _RawBlock
type _BlockKind is (_RegularBlock | _CommentBlock | _RawBlock)


type _Part is
  ( (_Literal, String) | _Pipe box | _PropNode
  | _If box | _IfNot box | _Loop box | _Block box )


// ===== FILTER INTERFACES =====

interface val Filter
  """
  A filter that takes only the piped input value, with no extra arguments.

  Template syntax: `{{ value | myfilter }}`
  """
  fun apply(input: String): String
    """
    Apply the filter to the input value and return the result.
    """

interface val Filter2
  """
  A filter that takes the piped input value and one extra argument.

  Template syntax: `{{ value | myfilter("arg1") }}` or
  `{{ value | myfilter(var) }}` where `var` is a template variable.
  """
  fun apply(input: String, arg1: String): String
    """
    Apply the filter to the input value with one extra argument.
    """

interface val Filter3
  """
  A filter that takes the piped input value and two extra arguments.

  Template syntax: `{{ value | myfilter("arg1", "arg2") }}` or with
  template variables as arguments.
  """
  fun apply(input: String, arg1: String, arg2: String): String
    """
    Apply the filter to the input value with two extra arguments.
    """

// Type alias for any filter arity.
// A filter registered in `TemplateContext` can be any of the three arities.
type AnyFilter is (Filter val | Filter2 val | Filter3 val)


// ===== BUILTIN FILTERS =====

primitive Upper is Filter
  """
  Converts the input to uppercase (ASCII).

  ```
  {{ name | upper }}
  ```
  """
  fun apply(input: String): String =>
    let out = input.clone()
    out.upper_in_place()
    consume out

primitive Lower is Filter
  """
  Converts the input to lowercase (ASCII).

  ```
  {{ name | lower }}
  ```
  """
  fun apply(input: String): String =>
    let out = input.clone()
    out.lower_in_place()
    consume out

primitive Trim is Filter
  """
  Strips leading and trailing whitespace from the input.

  ```
  {{ name | trim }}
  ```
  """
  fun apply(input: String): String =>
    let out = input.clone()
    out.strip()
    consume out

primitive Capitalize is Filter
  """
  Capitalizes the first character and lowercases the rest (ASCII).

  ```
  {{ name | capitalize }}
  ```
  """
  fun apply(input: String): String =>
    if input.size() == 0 then return "" end
    let out = recover iso String(input.size()) end
    var first = true
    for byte in input.values() do
      if first then
        if (byte >= 'a') and (byte <= 'z') then
          out.push(byte - 0x20)
        else
          out.push(byte)
        end
        first = false
      else
        if (byte >= 'A') and (byte <= 'Z') then
          out.push(byte + 0x20)
        else
          out.push(byte)
        end
      end
    end
    consume out

primitive Default is Filter2
  """
  Returns `arg1` when the input is empty, otherwise returns the input.

  ```
  {{ name | default("Anonymous") }}
  ```
  """
  fun apply(input: String, arg1: String): String =>
    if input.size() == 0 then arg1 else input end

primitive Title is Filter
  """
  Converts the input to title case (first character of each word uppercased,
  rest lowercased, ASCII only). Words are delimited by whitespace.

  ```
  {{ name | title }}
  ```
  """
  fun apply(input: String): String =>
    if input.size() == 0 then return "" end
    let out = recover iso String(input.size()) end
    var word_start = true
    for byte in input.values() do
      if (byte == ' ') or (byte == '\t') or (byte == '\n') or
        (byte == '\r')
      then
        out.push(byte)
        word_start = true
      elseif word_start then
        if (byte >= 'a') and (byte <= 'z') then
          out.push(byte - 0x20)
        else
          out.push(byte)
        end
        word_start = false
      else
        if (byte >= 'A') and (byte <= 'Z') then
          out.push(byte + 0x20)
        else
          out.push(byte)
        end
      end
    end
    consume out

primitive Replace is Filter3
  """
  Replaces all occurrences of `arg1` with `arg2` in the input.

  ```
  {{ name | replace("old", "new") }}
  ```
  """
  fun apply(input: String, arg1: String, arg2: String): String =>
    let out = input.clone()
    out.replace(arg1, arg2)
    consume out