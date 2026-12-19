# GitHub Issue — ponylang/templates

## STEP 1 — Open: https://github.com/ponylang/templates/issues/new

## STEP 2 — Paste this into the TITLE box:

Keyword prefix matching has no word-boundary check — properties like `iffy`/`ending` are silently misparsed

## STEP 3 — Paste everything between the <<<BEGIN and >>>END markers into the BODY box:

<<<BEGIN
`_Cursor.try_consume` (templates/parser.pony:132-144) matches keywords as
raw prefixes with no word-boundary check, and the keyword dispatch at
templates/parser.pony:178-203 trusts that match. When the suffix still
parses, the statement is miscompiled instead of falling back to a property.

Three observable failure modes, all reproduced on Linux with ponyc 0.78.2
against the unmodified upstream package:

1. Parse error on a legitimate property name:

    HTMLTemplate.parse("Hi {{ iffy }}!")   // raises
    HTMLTemplate.parse("A {{ ending }} B") // raises
    HTMLTemplate.parse("A {{ elsewhat }} B") // raises

2. Silent wrong output — worse, no error at all:

    let t = HTMLTemplate.parse("Hi {{ iffy }} there {{ end }}")?
    let v = TemplateValues
    v.update("iffy", "world")
    t.render(v)?   // => "Hi " — the body is dropped, iffy is never looked up

   The `if` prefix is consumed from `iffy`, `fy` becomes the condition, the
   missing `fy` is falsy, and the branch is skipped. No error, wrong output.

3. Keyword prefix hijacking breaks otherwise-valid templates — a property
   named `ending` inside a loop hijacks the loop close:

    HTMLTemplate.parse("{{ for item in items }}[{{ ending }}]{{ end }}")
    // raises: {{ ending }} consumed as {{ end }}, closing the loop and
    // orphaning the real {{ end }}

   while the identical shape with `{{ name }}` parses fine. Also raising:
   `{{ blocklist }}`, `{{ elsewhere }}`.

   Real keyword statements still work (`{{ if show }}yes{{ end }}` renders
   `yes`), so a word-boundary check is backward-compatible.

The intended behavior is already documented in the package itself:
templates/_test.pony:1151-1153 asserts that a keyword-only statement falls
through to a property (`"for"` parses to `_PropNode(name="for")`), and the
same fall-through works for `{{ forsale }}` — the loop rule fails to parse
and the property wins. But the `if` rule succeeds on `iffy`, so there is no
fallback there. The handling is inconsistent, and failure mode 2 shows the
result can be silently wrong output rather than an error.

Suggested fix: after consuming a keyword in `_StmtParser.parse`
(parser.pony:178-203), require a word boundary — the next character must be
whitespace or a trim marker (`-`), else `set_pos(saved)` and fall through.
This preserves every existing keyword form (they are always followed by
whitespace) while letting `iffy`, `ending`, `elsewhere`, `blocklist` parse
as properties.

Environment: ponylang/templates main branch, ponyc 0.78.2, Linux x86_64.
Found while re-implementing the package from scratch as a study exercise.
>>>END

## Notes for me/Albert (do NOT paste)

- Duplicate-checked before posting: `is:issue keyword` and `is:issue boundary`
  → 0 results.
- Full runnable repros live in `reversed-engineered/templates/repro-keyword-boundary/`
  (main.pony + stress-cases.pony) with captured outputs, in case a maintainer
  asks for the exact files.
- Verified twice, including negative controls (plain `{{ name }}` property,
  real `{{ if }}`, `{{ forsale }}` fall-through).
