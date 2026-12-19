# GitHub Issue Template — the fleet standard (modeled on valbytes #77)

Every upstream bug we report is filed from this exact shape. Two files in
`reversed-engineered/<repo>/issue<N>/`:

- `TITLE.txt` — one line, Title Case, no backticks/em-dashes, states the
  defect factually (e.g. "Keyword Prefix Matching Without Word Boundary in
  Statement Parser")
- `BODY.md` — paste-ready body, structure below. Nothing else in the file.

## BODY.md structure (fixed section order)

```
# Bug Report: <Same as title, or the fuller phrasing>

**Repository:** ponylang/<repo>
**Severity:** <High | Medium | Low>  <parenthetical impact note if needed>
**File:** `<primary file>`
**Lines:** <line list/ranges>

## Description
<What is wrong, plainly. Mechanism named. 1-2 short paragraphs.>

## Affected Code
<Quoted snippets from the upstream file with file:line context.>

## Impact
- **Correctness:** <what breaks>
- <extra bullets only when real: security, silent-wrong-output, scope>
- **Severity:** <level> — <one-line justification>

## Steps to Reproduce
<A runnable minimal program (use/actor Main) in a code block, then the ACTUAL
captured output. Never paste output you did not capture.>

## Expected Behavior
<What should happen, citing the project's own documented intent where possible.>

## Actual Behavior
<What happens instead.>

## Suggested Fix
<Concrete, minimal, in the project's own style. Include verified evidence:
"with exactly these changes the example compiles"/"negative control: real
keywords still work". If it may instead be intended, offer the doc alternative.>

## Environment
- <repo> version: <branch/release>
- Pony version: <x.y.z>
- Platform: Linux x86_64

## Additional Context
<Always: found during reverse-engineering exercise re-implementing from
scratch. Anything else verified: inconsistencies with the repo's own
tests/docs, duplicate checks performed (queries + results).>
```

## Rules

1. Before writing: duplicate-check GitHub (`is:issue <keywords>`), record the
   queries and result counts in a NOTES section BELOW a `---` in the working
   copy or in VERIFICATION.md — not in the pasted body.
2. Every claim in Affected Code/Steps was opened/ran THIS session against
   unmodified upstream. Compiler-blame is forbidden until proven; default to
   our own error during verification.
3. Severity honestly: docs bugs are Medium at most unless they lie about
   security; silent wrong output on valid input is High.
4. The poster is Albert (gInAmOsLaMi). Eplok never posts, only files the
   draft and records the issue number in SUBAGENTS.md after.
5. Old GITHUB_ISSUE.md single-file drafts (livery root) are superseded by the
   issueN/ folders; keep them as reference only.
