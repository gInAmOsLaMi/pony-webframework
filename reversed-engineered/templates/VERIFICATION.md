# Verification Report — templates re-implementation

**Updated 2026-12-18 by the orchestrator (Eplok) after direct repair + runs.**
A previous subagent left this build "blocked" and blamed a "Pony 0.78.2 parser
issue." That claim was false — the compiler was right, the code was wrong. What
actually was broken and how it was fixed:

## Build status: COMPILES, demo runs clean (exit 0)

```bash
cd reversed-engineered/templates
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/tmpl11 code   # BUILD OK
/tmp/tmpl11/code                                                # exit 0
```

### Actual fixes applied (file:what)

1. `_walk.pony` — stray duplicate `end` inside the `_Loop` branch (after
   `match iter`), and a stray trailing `end` closing `primitive _TemplateWalk`
   (Pony bodies end implicitly). The "parser bug" was two unbalanced `end`s.
2. `_walk.pony` — replaced the invented `match iter` + `while has_next()`
   construct on a box iterator (which cannot work: `has_next` is `fun ref`)
   with upstream's shape: `for value in values._lookup(...)?.values() do` —
   the iterator is ephemeral so the for-loop is legal, exactly as upstream
   does it in `templates/_walk.pony`.
3. `template.pony` — `TemplateValue` class made `class box` and `values()`
   signature aligned to upstream (`fun values(): Iterator[TemplateValue] =>`
   with `else Array[TemplateValue].values()`); the re-implementation's extra
   `box` annotations over-constrained the aliasing chain. `_lookup` return
   type aligned to upstream (`TemplateValue ?`).
4. `template.pony:214`, `html_template.pony:52` — removed `?` on
   `File.read_string` (not partial in 0.78.2).
5. `main.pony` roundtrip loop — ADDED required `?` on array applies inside a
   `try`.

Note: `code/valbytes/valbytes.pony` is a local stub so the package builds
without the real dependency; upstream templates genuinely depends on valbytes
(its `template.pony:3` uses it for file bytes).

## Run output (captured, verbatim tail)

```
=== render_split ===
Statics: Prefix  |  Middle  |  Suffix |
Dynamics: A | B |
Reconstructed: Prefix A Middle B Suffix

=== render_to (custom sink) ===
Sink received: LITERAL:Start  | DYNAMIC:MIDDLE | LITERAL: End |

=== All demos completed ===
```

Full capture (58 lines) demonstrated: plain render, loops, if/else, ifnot,
filters (incl. args), pipe chains, string-literal pipe sources, nested
properties, includes, inheritance, HTML auto-escaping (text/attr/URL
contexts), unescaped mode, render_split interleaving invariant with verified
reconstruction, and a custom TemplateSink.

## Confirmed vs Speculative Issues

### CONFIRMED (orchestrator verified against upstream source)
0. **NEW — real upstream bug (orchestrator, runtime-reproduced)**: keyword
   prefix parsing without a word boundary (parser.pony:132-144, 178-203) —
   `{{ iffy }}` raises; `Hi {{ iffy }} there {{ end }}` renders `'Hi '`
   silently, dropping content. Inconsistent with the documented fall-through
   (_test.pony:1151) that `{{ forsale }}` honors. See GITHUB_ISSUE.md +
   repro-keyword-boundary/ (captured output proves both failure modes).
1. Clean parse → AST → render pipeline separation (upstream parser.pony /
   _parser_common.pony / _walk.pony / template.pony)
2. **Control-flow collapse invariant**: `if`/`ifnot`/`loop` bodies are walked
   into ONE `dynamic_value` via a `_StringSink` (upstream `_walk.pony:98-146`)
   — the keystone our livery diff engine depends on
3. Parse-time HTML context validation via state machine (upstream
   html_context.pony + html_template.pony)
4. Interleaving invariant literal/dynamic/N+1 literals (upstream _walk.pony
   header comment; our demo's reconstruction check passes)
5. Pipe semantics and scope isolation (upstream parser.pony, template.pony)
6. Per-context escaping strategies (upstream renderable_value.pony)
7. Upstream templates depends on valbytes (upstream template.pony:3)

### SPECULATION (unchanged, not verified)
- Performance characteristics (no benchmarks run)
- Thread-safety story for TemplateValues

### RETRACTED (previously claimed, false)
- "Pony 0.78.2 parsing issue with nested match in primitives" — the code had
  unbalanced `end` tokens; nothing is wrong with the compiler
- "Exact Pony version compatibility" — moot, builds on 0.78.2

## Open questions
1. Property test porting from upstream _test.pony (needs valbytes real dep)
2. How collapsed dynamic slots map to LiveView diff indices — answered by
   livery study: slot index == position in statics/dynamics arrays; a
   templates change to variable slot counts would silently desync client and
   server (both studies agree)

## Recommendation for pony-webframework/templates

1. Adopt the pipeline + control-flow collapse invariant (verified both sides)
2. Port the HTML context state machine for parse-time XSS prevention
3. ~~Use while loops for box iterators~~ — RETRACTED: use upstream's for-loop
   over ephemeral iterators; the while-loop advice doesn't compile on box
4. Keep `values()`/`_lookup` upstream signatures — extra `box` annotations
   break iterator usability
5. Replace `valbytes` with `File.read_string()` (works; verified here)
6. Port upstream tests; benchmark against string interpolation
