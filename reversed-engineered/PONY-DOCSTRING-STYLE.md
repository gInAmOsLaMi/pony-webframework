# Pony Docstring Style — learned from upstream (2026-12-18)

Evidence base: valbytes, lori, mare, corral, stallion upstream clones + ponyc
stdlib (packages/builtin/array.pony). Albert's order: restyle the subagents'
reversed-engineered code to match THIS.

## The rules (what upstream actually does)

1. **Docstrings are `"""` blocks INSIDE the declaration body** — after the
   `=>` / type line, never C#-style `///` before it.
2. **First sentence states what the thing DOES, plainly**:
   "Add a U8 to the end of the array." / "Reset the internal state." /
   "Extracts a typed close status from a raw close frame payload."
   Imperative or third-person both appear; no "This method returns" openers.
3. **Extra paragraphs explain guarantees, limits, usage** — separated by a
   blank line. `### Usage:` sub-sections exist (valbytes _siphash).
4. **Identifiers in backticks** (`ValBytes`, `on_closed()`, `Array[U8] val`).
5. **NO param:/returns:/throws: tags** — one stray use across five repos;
   upstream does not use JavaDoc tags.
6. **Package doc**: a file named after the package (valbytes.pony) carries the
   module `"""` docstring at line 1, before the `use`s, describing what the
   package is for and which entry type to reach for.
7. **`\nodoc\`** on test Main/actors and internal helpers — load-bearing tooling
   for generated docs; every test declaration carries it.
8. Comments are sparse and durable (pony-comments): no section banners, no
   history, no narration.

## Deviations found in our deliverables (fix list)

| Repo | Issue | Fix |
|---|---|---|
| distributed-cycle-detection | all 6 files use `///` before-declaration comments; no module doc | convert to `"""` bodies; add cycle-detection.pony module doc |
| stallion | 5 section banners in status.pony (`// --- 1xx ---`) | delete banners |
| hobby | 8 section banners | delete banners |
| lori | no module doc in lori.pony; 4 narration comments | add package docstring; reword narration |
| mare, corral, appdirs, valbytes, livery | mostly conformant; livery test Main has \nodoc\ but other repos' _test.pony files lack it | add \nodoc\ to test declarations repo-wide |
| everywhere | "BUG PREVENTION:" markers (lori 88, corral 42) | KEEP — our mission marker, absorbed as docstring body lines |

## Execution

Handled directly by orchestrator (mechanical, low-risk, pre-rule): distcd
///->docstring conversion (verified compile+run after), 13 section banners
deleted (stallion/hobby), lori.pony markdown -> module docstring, ALPNProtocolName
type syntax fix. Everything BEYOND that — especially re-deriving lori's FFI
surface — belongs to the FIXUP pony (Laguna), not Eplok. Albert's rule stands:
research and implementation are the ponies' job.
