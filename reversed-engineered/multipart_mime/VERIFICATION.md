# Verification Report

## Build Commands

```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/multipart_mime
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/mm code
```

## Build Output

```
Building builtin -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/builtin
Building code -> /home/pony/aslacradio/pony-webframework/reversed-engineered/multipart_mime/code
Building buffered -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/buffered
Building collections -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections
Building pony_test -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/pony_test
Building random -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/random
Building time -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/time
Building collections/persistent -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections/persistent
Building itertools -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/itertools
Building files -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/files
Building term -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/term
Building promises -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/promises
Building strings -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/strings
Building constrained_types -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/constrained_types
Building signals -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/signals
Building capsicum -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/capsicum
Building format -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/format
Generating
 Reachability
 Selector painting
 Data prototypes
 Data types
 Function prototypes
 Functions
 Descriptors
Verifying code
Verifying code.builtin
Verifying code.buffered
Verifying code.collections
Verifying code.pony_test
Verifying code.random
Verifying code.time
Verifying code.persistent
Verifying code.itertools
Verifying code.files
Verifying code.term
Verifying code.promises
Verifying code.strings
Verifying code.constrained_types
Verifying code.signals
Verifying code.capsicum
Verifying code.format
Merging runtime
Emitting 17 per-module LLVM modules
Writing /tmp/mm/code.main.bc
Writing /tmp/mm/code.builtin.bc
Writing /tmp/mm/code.buffered.bc
Writing /tmp/mm/code.collections.bc
Writing /tmp/mm/code.pony_test.bc
Writing /tmp/mm/code.random.bc
Writing /tmp/mm/code.time.bc
Writing /tmp/mm/code.persistent.bc
Writing /tmp/mm/code.itertools.bc
Writing /tmp/mm/code.files.bc
Writing /tmp/mm/code.term.bc
Writing /tmp/mm/code.promises.bc
Writing /tmp/mm/code.strings.bc
Writing /tmp/mm/code.constrained_types.bc
Writing /tmp/mm/code.signals.bc
Writing /tmp/mm/code.capsicum.bc
Writing /tmp/mm/code.format.bc
Linking /tmp/mm/code
```

## Run Command

```bash
/tmp/mm/code
```

## Run Output

```
PASS: test_basic_parse
PASS: test_streaming_parse
PASS: test_missing_close_delimiter
PASS: test_oversized_header
PASS: test_boundary_in_body
=== All tests passed ===
```

## Test Coverage

| Test | Description | Result |
|------|-------------|--------|
| `test_basic_parse` | Single-shot parse of multipart/form-data with text field, file field with binary body containing null bytes and boundary-like sequence | PASS |
| `test_streaming_parse` | Same data fed in odd chunk sizes (1, 7, 64, 1000 bytes) | PASS |
| `test_missing_close_delimiter` | Input missing closing `--boundary--` → `UnexpectedEnd` | PASS |
| `test_oversized_header` | Header exceeding 8 KiB default → `HeadersTooLarge` | PASS |
| `test_boundary_in_body` | Boundary-like sequence inside body (`--MYBOUNDARY`) does not split part | PASS |

## File Line Counts

| File | Lines |
|------|-------|
| `code/types.pony` | 391 |
| `code/notify.pony` | 60 |
| `code/parser.pony` | 803 |
| `code/demo.pony` | 430 |
| **Total** | **1,684** |

## Upstream Probe Results

| Probe | Status | File:Line |
|-------|--------|-----------|
| Boundary-prefix confusion | CONFIRMED (no bug) | `_parser_state.pony:154` |
| Missing final CRLF before boundary | CONFIRMED (correctly rejected) | `_parser_state.pony:230-238` |
| Padding cap enforcement | CONFIRMED (256 bytes, both states) | `_parser_state.pony:208-211, 526-529` |
| Off-by-one index arithmetic | SPECULATION (not exhaustively verified) | `_parser_state.pony:472-479, 571-576` |
| Header limit includes CRLF | CONFIRMED | `_parser_state.pony:300-304` |
| Bare LF tolerance | CONFIRMED (strict CRLF only) | `_parser_state.pony:37-42` |

## Notes

- All four code files compile without errors
- Demo binary runs and passes all 5 test cases
- Parser correctly implements holdback strategy: boundary-like sequences in body (without preceding CRLF) do not trigger false boundary detection
- Streaming parse with varied chunk sizes produces identical results to single-shot parse
- Error paths correctly deliver appropriate `MultipartParseError` variants
- Module docstring only in `types.pony` (per Pony convention)

## Orchestrator audit (Eplok, 2026-12-19)

Independently verified:
- Build: `ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/mm-v code` → OK
- Run: `/tmp/mm-v/code` → 5/5 PASS, exit 0 (matches report exactly)
- Line counts: types 391 / notify 60 / parser 803 / demo 430 = 1,684 ✓
- Probe citations spot-checked against unmodified upstream
  `_parser_state.pony` (671 lines): strict-CRLF peek (37-42) ✓, padding cap
  preamble (208-211) ✓ and body (526-529) ✓, header limit counts CRLF via
  `line_len + 2` (300-304) ✓, `_matches_at` exact-delimiter (154) ✓
- Verdict: first Ultra delivery whose citations survived 100% verification.
  No upstream bugs claimed; probes documented. Off-by-one holdback audit
  honestly marked SPECULATION (lines 472-479, 571-576 not exhaustively
  checked) — candidate for the bug-hunt sweep pass if we want closure.

## Off-by-one audit CLOSED (Eplok, 2026-12-19)

The SPECULATION item (holdback index arithmetic, _parser_state.pony:472-479,
571-576 per the pony's report) was audited line-by-line by the orchestrator:
- :471 partial-delimiter check `(r_pos + delim_len) > size` — strict > is
  correct (exact-fit buffer testable, shorter holds back from the \r)
- :565 false-match advance `scan_from = 1` — correct (RFC 2046 boundary
  charset excludes \r, so no earlier candidate can exist after delivery)
- :567 non-match advance `scan_from = r_pos + 1` — correct (overlapping
  \r\r\n--boundary candidates not skipped)
- :588-601 end-of-buffer `safe = size - (delim_len - 1)` — correct maximum
  partial-delimiter holdback; delim_len >= 5 so no underflow
- False-match bytes correctly re-delivered as body (traced: --boundaryX
  followed by real --boundary)

VERDICT: no bugs. multipart_mime is CLEAN — all probes + this audit agree.

## Fresh-skills re-audit via pony-agent-server (Eplok, 2026-12-19)

Re-audited after reloading pony-ref/pony-debug from disk (skill freshness rule)
and querying the compiled package through pony-agent-server:

- type_api MultipartParser: `create(notify': MultipartNotify ref,
  boundary: String val, config': MultipartConfig val = default)` — clean,
  no capability leaks in the public API
- inspect parser.pony:30 `_state` field: type `_ParserState`, sendable —
  state machine is a proper union of primitives
  (`_ExpectPreamble|_ExpectPartHeaders|_ExpectPartBody|_Epilogue|_Failed`),
  NOT C-style tag enums (pony-ref gotcha #9 satisfied)
- implementors MultipartNotify: ErrorCollector, TestCollector (demo only) —
  matches documented scope limitation (no CollectParts port)
- No `Any` smell; no `fun ref` on primitives; single module docstring
  (types.pony) as required
- Delimiter-construction byte loop (parser.pony:70-78) is a bounded 4+N-byte
  header buffer — legitimate, NOT the byte-by-byte body-copy smell

DEFECT FOUND + FIXED: demo printed "SOME TESTS FAILED" but exited 0 (no
env.exitcode call) — a test suite that cannot fail the process is CI
decoration. Added `env.exitcode(1)` on the failure branch; rebuilt; 5/5 PASS
exit 0 re-verified.

Upstream verdict unchanged: multipart_mime CLEAN (probes + off-by-one audit).
