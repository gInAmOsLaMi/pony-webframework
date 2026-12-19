# Record: reactive_streams — async streaming with backpressure (Publisher/Subscriber/Subscription, Unicast + Broadcast managers)

status: audited-partial   # core verified; probe follow-up in flight
verdict: pending (probe evidence completion)
pony: Ultra ses_d7308e3c3ffeMMY8nvrn6NVPVT (respawn #3 after Lightning #2 rejection + Ultra #1 429)
audit_by: Eplok, Dec 19 (personal rebuild + rerun + upstream file:line)

## Audit findings (Eplok, personal)

VERIFIED TRUE:
- clone sanctity: pristine clone clean (git status empty)
- inventory parity: 11 code files + 3 docs, line counts EXACT vs report
- rebuild: exit 0; test suite 17/17 pass (my own run)
- probe_request_zero: real upstream harness (absolute-path use), 2/2,
  output matches VERIFICATION.md verbatim
- architecture claims: _min_request/_max_request confirmed at upstream
  broadcast.pony:11-12, publish paths :60/:70; _reset idempotence and
  queue_position findings consistent with source
- report/doc agreement: no inversion this time; honest 10/10 NOT-A-BUG
  posture matches the doc

GAP (follow-up sent to same session):
- Probes 2-10 cited the RE-IMPLEMENTATION's tests as upstream evidence;
  only probe 1 actually compiled against upstream. Classifications may
  be right but were unproven. Follow-up: 7 more upstream harnesses
  (double-subscribe, zero-subs, overflow, cancel, error-after-complete,
  complete-after-cancel, re-subscribe), real captures, doc rewrite;
  divergences to be reported loudly.

## Layout

code/ (11 files + test.pony 1,150L) · probe/probe_request_zero/ ·
README.md (157L) · POTENTIAL_UPSTREAM_BUGS.md (323L, being revised) ·
VERIFICATION.md (241L, being extended)

## Check

pass-conditional — final verdict after probe follow-up lands and is
re-audited (harness builds, captures verbatim, classifications match).
