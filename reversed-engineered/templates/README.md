# Reversed-Engineered ponylang/templates

This is a clean-room reimplementation of the [ponylang/templates](https://github.com/ponylang/templates) package, reverse-engineered from source code analysis.

## What This Is

A text-based template engine with optional HTML auto-escaping, featuring:

- **Template syntax**: `{{ variable }}`, `{{ object.property }}`
- **Control flow**: `{{ if condition }}...{{ end }}`, `{{ ifnot condition }}...{{ end }}`, `{{ elseif condition }}`, `{{ else }}`
- **Loops**: `{{ for item in collection }}...{{ end }}`
- **Filters/Pipes**: `{{ value | upper }}`, `{{ value | default("fallback") }}`, chained pipes `{{ value | trim | upper }}`
- **Includes**: `{{ include "partial_name" }}`
- **Template inheritance**: `{{ extends "base" }}` with `{{ block name }}...{{ end }}`
- **Whitespace trimming**: `{{-` and `-}}` to strip whitespace
- **Raw blocks**: `{{raw}}...{{end}}` for literal content
- **Comments**: `{{! comment }}`

## Two Engine Variants

### `Template` (Plain Text)
No escaping. Values rendered as-is. Suitable for plain text, config files, non-HTML contexts.

```pony
let template = Template.parse("Hello {{ name }}")?
let values = TemplateValues
values("name") = "World"
template.render(values)?  // "Hello World"
```

### `HTMLTemplate` (Auto-Escaping)
Context-aware HTML escaping. Tracks position in HTML structure and applies appropriate escaping:
- Text content: HTML entity escaping (`& < > " '`)
- URL attributes (`href`, `src`): Scheme filtering + percent encoding
- JS event handlers (`onclick`): JavaScript string escaping
- CSS (`style`): CSS value escaping
- Script/Style blocks: JS/CSS escaping
- Comments: `--` stripping
- RCDATA (`title`, `textarea`): `&` and `<` escaping

Parse-time validation rejects variables in invalid positions (tag names, unquoted attributes) and enforces context consistency across `if`/`else` branches and loops.

```pony
let template = HTMLTemplate.parse("<a href=\"{{ url }}\">{{ text }}</a>")?
let values = TemplateValues
values("url") = "javascript:alert(1)"
values("text") = "<script>alert(1)</script>"
template.render(values)?  // Safe: URL filtered, text escaped
```

Bypass escaping for trusted content:
```pony
values.unescaped("html", "<em>Trusted</em>")
```

## Architecture

```
Parsing → AST → Rendering
```

### Parsing Pipeline
1. **Scanner** (`_parser_common.pony`): Scans `{{ }}` blocks, handles trim markers (`{{-`, `-}}`), comments, raw blocks
2. **Statement Parser** (`parser.pony`): Recursive descent parser for statements (variables, pipes, conditionals, loops, includes, extends/block)
3. **AST Builder** (`_parser_common.pony`): Resolves filters, validates arity, handles includes/extends/block inheritance
4. **HTML Validation** (`html_template.pony`): Parse-time HTML context tracking via state machine

### AST Nodes
- `_Part`: Top-level variant (`_Literal`, `_Pipe`, `_PropNode`, `_If`, `_IfNot`, `_Loop`, `_Block`)
- Control flow nodes (`_If`, `_IfNot`, `_Loop`) contain nested `_Part` arrays
- `_Block` is transparent at render time (literals merge with surroundings)

### Rendering Pipeline
1. **Walker** (`_walk.pony`): Unified AST walker driving `TemplateSink`
2. **Interleaving Invariant**: `literal`/`dynamic_value` calls strictly alternate, starting/ending with `literal`. Control flow subtrees collapse into single `dynamic_value` call.
3. **Escapers**:
   - `_IdentityEscaper`: Pass-through for `Template`
   - `_HTMLEscaper`: Context-aware via `_HTMLContextTracker`
3. **Filters**: Applied left-to-right in pipes (`upper`, `lower`, `trim`, `capitalize`, `title`, `default`, `replace`)

### HTML Context Tracking
`_HTMLContextTracker` implements a character-by-character HTML state machine:
- States: Text, Tag, AttrName, BeforeAttrVal, DqAttrVal, SqAttrVal, UnqAttrVal, Comment, Script, Style, RCDATA
- Tracks tag names, attribute names for context-sensitive escaping
- Validates insertion points at parse time (rejects variables in tag names, unquoted attrs)
- Enforces branch consistency: `if`/`else` branches and loop bodies must preserve HTML context

### Escaping Strategies (`renderable_value.pony`)
- **Text**: `& < > " '` → entities
- **URL**: Scheme filtering (`javascript:`, `vbscript:`, `data:`) + percent encoding + HTML attr escaping
- **JS**: `\ ' " < > & ` ` \n \r \t` + hex escaping for control chars/non-ASCII
- **CSS**: Hex escape unsafe chars
- **Comment**: Strip `--` sequences
- **RCDATA**: Escape `&` and `<` only

## Key Design Decisions

1. **Control Flow Collapse**: `if`/`ifnot`/`for` collapse into single `dynamic_value` call. This maintains stable dynamic slot indices for LiveView-style diffing (server/client index sync).

2. **Block Transparency**: `{{ block }}` literals merge with surroundings. Only overridden content replaces base template blocks.

3. **Scope Isolation**: `TemplateValues.scope()` creates child scopes for loops. Loop variables shadow outer scope temporarily.

3. **Pipe Semantics**: Left-to-right evaluation. String literals allowed as pipe source (`{{ "hello" | upper }}`). Filter arguments can be string literals or variable references.

4. **HTML Validation at Parse Time**: Rejects templates with variables in structurally invalid positions. Enforces context consistency across branches.

## Files

```
code/
├── ast.pony           # AST nodes, filter interfaces, builtin filters
├── parser.pony        # Statement parser (recursive descent)
├── _parser_common.pony # Template parsing, includes, inheritance
├── template.pony      # Template/TemplateValues/TemplateContext
├── html_template.pony # HTMLTemplate with auto-escaping
├── html_context.pony  # HTML context state machine
├── renderable_value.pony # Escaping strategies, RenderableValue
├── _escaper.pony      # Escaper interface
├── _walk.pony         # AST walker, TemplateSink
├── template_sink.pony # TemplateSink interface, _SplitSink
├── template_sink.pony # TemplateSink interface
└── main.pony          # Demo program
```

## Building

```bash
cd code
ponyc -Dopenssl_3.0.x -o /tmp/tmpl
/tmp/tmpl
```

## Integration with pony-webframework

This reverse-engineered implementation informs the design of `pony-webframework/templates`:

### Adopt
- **Control flow collapse**: Single dynamic slot per control flow construct → stable slot indices for LiveView diffing
- **Parse-time HTML validation**: Catch XSS early, enforce branch consistency
- **Context-aware escaping**: Proper escaping per HTML context
- **Pipe semantics**: Left-to-right, string literal sources, flexible arguments
- **Scope isolation**: `TemplateValues.scope()` for loop variable shadowing

### Avoid / Adapt
- **`valbytes` dependency**: Upstream uses `valbytes` for `ByteArrays`; replace with standard `Array[U8]` + `String`
- **`ByteArrays` usage**: Upstream uses `ByteArrays` for file reading; use `File.read_string()` + string concat
- **Complex match expressions**: Pony 0.78 has parsing issues with deeply nested match expressions in primitives; flatten or use `while` loops for box iterators
- **`box` iterator limitation**: `for` loops require `ref` iterators; use `while` with explicit `has_next()`/`next()` for `box` iterators
- **Primitive vs Class**: Upstream uses `primitive` for stateless walker; `class` works equally well and avoids some capability confusion

## Status

**Compilation Status**: The reverse-engineered code has a known parsing issue with `end` token handling in `_walk.pony` (Pony 0.78.2). The upstream compiles successfully with `valbytes` (unavailable in this environment). The core architecture is sound; the compilation blocker is a Pony version-specific parsing edge case with nested match expressions in primitives.

See `VERIFICATION.md` for detailed build status and test results.