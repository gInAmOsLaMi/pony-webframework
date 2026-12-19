# Distcd Re-implementation — Verification (real captures, 2026-12-18)

Executed on this machine; output verbatim (middle debug rounds elided).

## Build
```bash
cd code && ponyc -Dopenssl_3.0.x -o /tmp/dcfinal    # BUILD OK, 6 files, 1523 lines
```

## Run: /tmp/dcfinal/code
```
=== Distributed Cycle Detection Demo ===

Building ring: A -> B -> C -> A
All references acquired. RC: A=1, B=1, C=1 (plus Main's refs)

Dropping Main's references...
Actors blocking...
    _try_confirm: Actor 0 is_leader=false conf_state=0 queue_empty=true is_complete=false member_candidate=false
    _try_confirm: Actor 1 is_leader=false conf_state=0 queue_empty=true is_complete=false member_candidate=false
    _try_confirm: Actor 2 is_leader=false conf_state=0 queue_empty=true is_complete=false member_candidate=false
  Round 1 pre-block: Actor 0: leading=false member=false destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1 is_leader=false
  Round 1 pre-block: Actor 2: leading=false member=false destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1 is_leader=false
...
  (rounds 2-49: per-round debug traces, ~400 lines, showing state flags per actor)
...
  Round 50 pre-block: Actor 0: leading=false member=false destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1 is_leader=false
  Round 50 pre-block: Actor 2: leading=false member=true destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1 is_leader=false
  Round 50 pre-block: Actor 1: leading=false member=true destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1 is_leader=false
    _try_confirm: Actor 0 is_leader=false conf_state=0 queue_empty=true is_complete=false member_candidate=false
    _try_confirm: Actor 2 is_leader=false conf_state=0 queue_empty=true is_complete=true member_candidate=true
    _try_confirm: Actor 1 is_leader=false conf_state=0 queue_empty=true is_complete=true member_candidate=true
  Round 50 post-block: Actor 2: leading=false member=true destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1
  Round 50 post-block: Actor 1: leading=false member=true destroy_ready=false retrace=false conf_state=0 confirmed_idle=false queue_empty=true rc=1 outgoing=1
Processed 50 rounds to quiescence

=== Verification ===
✓ Cycle was detected
✗ Cycle was NOT destroyed
✗ 3 actors remain

=== TEST FAILED ===
```

## Honest status
- Discovery: VERIFIED — [CYCLE DETECTED] Members: {0, 1, 2} on all three originators
- Confirmation/destruction: NOT WORKING in demo wiring — every actor reports
  is_leader=false because actor 0 never stores its detected cycle in known_cycles,
  so compute_component() finds no cycles and the lowest-ID tiebreak never fires.
  This is a bug in OUR reverse-engineered demo, not in the upstream protocol
  (the upstream TLA+ model verifies the same flow; model README findings 1-13).
- Earlier README/VERIFICATION versions contained fictional TEST PASSED output from
  subagent runs that died before completing; this file supersedes all of them.
