# .ci-scripts — pony-webframework

Automation for verification without agents in the loop. Patterns
adopted from ponylang/ponyc `.ci-scripts` (Dec 19, Albert's order):
deterministic scripts decide WHAT to verify and RUN the verification;
agents are invoked only for work that needs judgment.

## Conventions (from ponyc's .ci-scripts/AGENTS.md, adopted verbatim
## where applicable)

- Python: standard library ONLY. No pip installs, ever.
- Every script with testable logic gets a standalone `*_test.py`:
  python3-runnable, prints a one-line summary, exits 0 success /
  1 failure. CI (and any runner) discovers them by glob — no
  registration.
- Break each new or changed assertion once: run the test, confirm the
  assertion FAILS, restore it. (Fail-without-fix, applied to the
  automation itself.)
- Empty or truncated input to a suite-selector means RUN EVERYTHING.
  An empty listing means the producer failed, not that nothing
  changed — skipping risks a false green.
- Broken-glob guard: a runner that discovers zero work items exits
  nonzero with an error. Zero is never silently green.

## Scripts

- `test_all.py` — build + test every package under `packages/` with
  the house compiler. Packages WITH `_test*.pony`: compile the test
  binary and run it. Packages WITHOUT tests: compile-only gate
  (catches syntax/type/stdlib-drift breakage). One-line summary per
  package; exit nonzero on any failure. Env: `PONYC` overrides the
  compiler path (default: the house compiler; fallback: ponyup 0.78.2).
- `changed_suites.py` — changed paths (stdin, one per line, or
  `--diff <git-ref>`) in; `suite <package>=true|false` out. A package
  runs when it changed OR when a package it depends on changed
  (dependency graph embedded, extracted from `use` lines Dec 19).
  `.ci-scripts/**` or any non-package path change → all suites true.
- `changed_suites_test.py` — self-test for the selector logic.

## Local run

```bash
python3 .ci-scripts/test_all.py            # full verification
python3 .ci-scripts/changed_suites.py --diff HEAD~1   # what needs re-running
find .ci-scripts -name '*_test.py' -print0 | xargs -0 -n 1 python3
```

## Compiler policy

House compiler (`/home/pony/aslacradio/ponyc-main/build/release/ponyc`)
for all runs; pinned ponyup 0.78.2 for reproducibility checks cited in
issues. Build flags: `-Dopenssl_3.0.x` always (http/webserver/websocket
carry SSL), `--debug` for test builds, plain `-p packages` chains —
NO Corral, fleet-wide.
