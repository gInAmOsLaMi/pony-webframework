# Deliverable Code Quality Audit — reverse-engineered/*

**Date:** 2026-12-18 | **Auditor:** Eplok | **Standard:** pony-comments, pony-prose,
pony-ref, pony-code-principles (loaded skills)
**Scope:** all delivered repos except templates (in flight)

## Scorecard

| Repo | Docstrings | Clean | Issues found | Grade |
|---|---|---|---|---|
| lori | 9/11 files | mostly | 4 history-narrating comments; 88 "BUG PREVENTION:" markers (great for our mission, non-standard style) | A- |
| valbytes | 4/5 | yes | 1 TODO, zero `embed` | B+ |
| stallion | 44/46 | mostly | **5 section-banner comments** (`// --- 1xx ---` in status.pony) — ponylang style bans these | B |
| hobby | 40/40 | yes | **8 section banners**, good embed usage (16) | B+ |
| mare | 17/17 | yes | zero embed, 1 narration line | A- |
| appdirs | 1/1 | yes | clean | B+ |
| corral | 17/17 | yes | zero embed; 42 "BUG PREVENTION" markers | A- |
| livery | 21/21 | yes | **5x `Any val` in the message bus API** — faithful to upstream's design, but pony-ref flags `Any` as a smell; 34 `let` vs 2 `embed` | B |
| distributed-cycle-detection | `///` style only | mixed | **module doc claims "Using ref capabilities consistently to avoid capability mismatches" — that claim caused the code we had to fix (val/ref leaks); the comment was the bug's alibi.** non-docstring comment style diverges from ponylang convention | C+ |

## Cross-cutting patterns

1. **Docstring coverage is genuinely good** (only 1 formulaic opener found across
   ~180 files). The ponies mostly state what the thing DOES — pony-prose passes.
2. **Section banners** (stallion, hobby): `// --- 1xx Informational ---` style.
   pony-comments explicitly bans separator comments. Cosmetic, easy sweep.
3. **`embed` underused everywhere except hobby** — pony-ref says prefer embed for
   class fields. Our own framework code should; for faithful re-implementations
   matching upstream is acceptable. Decision: fix in OUR packages, leave
   reversed-engineered/ as-is (they are studies, not shippable libs).
4. **`Any val` in livery's PubSub** mirrors upstream livery — keep the faithfulness,
   but note it as an improvement candidate for our own websocket/hotreload bus.
5. **Lying comment risk (distcd)**: a docstring asserted the design that prevented
   the compile errors. Confirms the rule: read code, not claims.

## Actions

- None blocking. These folders are STUDIES — do not churn-fix them.
- Bake the standards into OUR framework packages during Phase 3:
  no section banners, prefer embed, no bare Any in new APIs, docstrings say
  what the thing does, BUG PREVENTION markers only where an invariant is
  unrepresentable in code.
- When templates delivers, grade it on this same rubric.
