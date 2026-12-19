# ponyc-llm-skills — gInAmOsLaMi fork

This is a fork of ponylang/ponyc-llm-skills, the repository that ships the
pony-* LLM skills (pony-skills, pony-ref, pony-code-principles, and others).

## What this branch adds

The `add-fleet-pipeline` branch adds a fleet-pipeline skill: a subagent
orchestration pipeline with three reference files:

- `references/spawn-contract.md` — checklist for subagent prompts
- `references/audit-protocol.md` — six-step verification order + fabrication
  patterns table
- `references/0.78-api-drift.md` — ponyc 0.78.2 API drift catalog

## NOTE on upstream CONTRIBUTING

General-purpose process skills are out of scope per the upstream CONTRIBUTING
guidelines. This branch is a private extension of the fork, not an upstream PR
candidate. The 0.78 API drift knowledge could possibly be reshaped as a
pony-ref reference upstream someday, but the pipeline process skills themselves
will not be submitted upstream.

## Record folder

Reversed-engineered record lives at:
reversed-engineered/ponyc-llm-skills/