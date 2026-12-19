# Record: reactive_streams — async streaming with backpressure (Publisher/Subscriber/Subscription, Unicast + Broadcast managers)

status: audited
verdict: no-bugs (clean package; 10/10 probes EXECUTED against upstream, all NOT-A-BUG)
pony: Ultra ses_d7308e3c3ffeMMY8nvrn6NVPVT (respawn #3 + follow-up round)
audit_by: Eplok, Dec 19 — two personal audit rounds

## Audit summary (round 1 + round 2)

Round 1 verified: clone sanctity clean; inventory parity exact; rebuild
exit 0; suite 17/17 on my own run; probe_request_zero genuinely compiles
against upstream (absolute-path use) 2/2 verbatim-matching captures;
architecture claims true at upstream broadcast.pony:11-12,60,70
(_min_request/_max_request dual-counter publish paths). GAP found:
probes 2-10 cited reimplementation tests as upstream evidence.

Round 2 (after follow-up): 8 harnesses / 1,063 lines on disk; I built
and ran ALL 8 myself — 18 upstream tests: 16 passed on first loop,
probe_resubscribe_after_reset flaked once under post-build CPU load
(1s long_test budget), then PASSED 3/3 standalone reruns; their
VERIFICATION captures match. Docs rewritten with real per-probe
build/run/output sections. Byte-vs-line confusion in the final report
(16,842 "lines" = bytes; file is 449 lines) — cosmetic.

Verdict: ponylang/reactive_streams is CLEAN. Behavioral discovery
worth keeping: error-after-complete is SILENTLY IGNORED upstream
(subscriber removed by _reset before a second terminal signal) — the
reimplementation matches. Flake note: probe harnesses use 1s
long_test budgets; rerun standalone before believing a failure.

## Layout

code/ (11 files + test.pony 1,150L, suite 17/17) · probe/ (8 upstream
harnesses, 18 tests) · README.md · POTENTIAL_UPSTREAM_BUGS.md (449L,
executed table) · VERIFICATION.md (450L, captured commands+outputs)

## Check

pass
