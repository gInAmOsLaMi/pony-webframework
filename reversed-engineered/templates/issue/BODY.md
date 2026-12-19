# Bug Report: Keyword Prefix Matching Without Word Boundary in Statement Parser

**Repository:** ponylang/templates  
**Severity:** High  
**File:** `parser.pony`  
**Lines:** 132-144, 178-203

## Description

When parsing a statement inside `{{ }}`, the keyword rules consume their
keyword as a raw prefix match. No word boundary is required after the
keyword. If the remaining text after the consumed prefix still parses as
the keyword's continuation, the statement is misparsed as the keyword
instead of falling back to a property lookup. Legitimate property names
that begin with a keyword — `iffy`, `ending`, `elsewhat`, `blocklist`,
`elsewhere` — are affected.

## Affected Code

In `parser.pony`, `_Cursor.try_consume` matches a raw prefix:

    fun ref try_consume(prefix: String): Bool =>
      let remaining = _data.size() - _pos
      if remaining < prefix.size() then return false end
      ...

and `_StmtParser.parse` trusts that match (lines 178-203):

    // if
    if cursor.try_consume("if") then
      try return _parse_if_kw(cursor)?
      else cursor.set_pos(saved)
      end
    end

For `{{ iffy }}`, `"if"` is consumed, then `_parse_if_kw` parses the
condition as the property `fy` and returns an `_IfNode` successfully. The
statement `iffy` is silently compiled as `if fy`.

## Impact

- **Correctness:** Templates with property names starting with a keyword
  raise a parse error (`"Hi {{ iffy }}!"`, `"A {{ ending }} B"`,
  `"{{ blocklist }}"`, `"{{ elsewhere }}"`) even though the names are
  legal properties — `{{ ending }}` inside a loop also hijacks the loop's
  `{{ end }}`, orphaning the real one and breaking an otherwise-valid
  template.
- **Silent wrong output — the severe case:** when the surrounding text
  happens to close the accidentally-opened block, no error is raised and
  content is dropped:

        let t = HTMLTemplate.parse("Hi {{ iffy }} there {{ end }}")?
        let v = TemplateValues
        v.update("iffy", "world")
        t.render(v)?   // => "Hi "  — "there" dropped, iffy never looked up

- **Inconsistency:** the package's own test (`_test.pony:1151-1153`)
  documents the intended fall-through — `"for"` alone must parse as
  `_PropNode(name="for")` — and `{{ forsale }}` does render correctly as
  a property because the loop rule fails and falls back. The `if`, `end`,
  `else` and `block` rules succeed on the wrong prefix instead, so those
  names never get the same fallback.
- **Severity:** High — a template engine must not silently render wrong
  content for valid input.

## Steps to Reproduce

    use "templates"

    actor Main
      new create(env: Env) =>
        // control: plain property works
        try
          let t1 = HTMLTemplate.parse("Hi {{ name }}!")?
          let v1 = TemplateValues
          v1.update("name", "Albert")
          env.out.print("control: " + t1.render(v1)?)
        end

        // bug: property name starting with a keyword
        try
          let t2 = HTMLTemplate.parse("Hi {{ iffy }} there {{ end }}")?
          let v2 = TemplateValues
          v2.update("iffy", "world")
          env.out.print("iffy: '" + t2.render(v2)? + "' (expected 'Hi world there ')")
        else
          env.out.print("iffy: raised")
        end

        // bug: keyword prefix hijacks loop close
        try
          HTMLTemplate.parse("{{ for item in items }}[{{ ending }}]{{ end }}")?
          env.out.print("ending-in-loop: parsed")
        else
          env.out.print("ending-in-loop: parse error")
        end

        // control: real keyword statements still work
        try
          let t4 = HTMLTemplate.parse("{{ if show }}yes{{ end }}")?
          let v4 = TemplateValues
          v4.update("show", "1")
          env.out.print("real if: " + t4.render(v4)?)
        end

Output on main branch:

    control: Hi Albert!
    iffy: 'Hi ' (expected 'Hi world there ')
    ending-in-loop: parse error
    real if: yes

## Expected Behavior

`{{ iffy }}` should render the property `iffy`, the same way `{{ forsale
}}` renders the property `forsale` today — keyword rules should only fire
when the keyword is a complete word, consistent with the fall-through
documented by `_test.pony:1151`.

## Actual Behavior

`iffy`, `ending`, `elsewhat`, `blocklist`, `elsewhere` are consumed as
keyword + partial name. Depending on surrounding content this produces a
parse error on a valid template, or silently wrong rendered output.

## Suggested Fix

Require a word boundary after consuming a keyword in `_StmtParser.parse`
(lines 178-203): the next character after the keyword must be whitespace
or a trim marker (`-`), otherwise reset and fall through:

    if cursor.try_consume("if") then
      if cursor.at_word_boundary() then
        try return _parse_if_kw(cursor)?
        else cursor.set_pos(saved)
        end
      else
        cursor.set_pos(saved)
      end
    end

All existing keyword statements are already followed by whitespace, so
this is backward-compatible (verified: `{{ if show }}yes{{ end }}` still
renders `yes` after the equivalent change in my local copy).

## Environment

- templates version: main branch
- Pony version: 0.78.2
- Platform: Linux x86_64

## Additional Context

This bug was discovered during a reverse-engineering exercise where the
templates package was re-implemented from scratch. The re-implementation
required a keyword boundary for properties to round-trip correctly, which
is what led to spotting the missing check here. The same class of issue
appears at every keyword rule in the dispatch block (parser.pony:178-203):
misparse or raise cases are reproduced above for if, end, else, and block;
`for`, `include` and `extends` fall through cleanly only because their
continuations (an `in` clause / a quoted name) fail to parse.
