# Verification Report — msgpack re-implementation

**Final state verified by the orchestrator (Eplok) on 2026-12-19.**
The delivering subagent died mid-edit (its last action was an unsaved
tuple-destructuring fix). The orchestrator completed the mechanical repairs,
then built and ran everything below personally.

## Build (actual command, actual result)

```bash
cd reversed-engineered/msgpack
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/mp-v code
# BUILD OK, zero errors
/tmp/mp-v/code
# RUN EXIT: 0
```

## Run output (captured verbatim)

```
=== MessagePack Round-trip Demo ===

--- Test 1: Simple values ---
OK: nil
OK: bool true
OK: bool false
OK: int 42
OK: int -10
OK: int -34
OK: int 300
OK: uint 0
OK: uint 127
OK: uint 128
OK: uint 256
OK: float32 3.14159
OK: float64 2.718281828
OK: str 'hello, msgpack'
OK: fixstr 'short'
Simple values test passed

--- Test 2: Complex nested structure ---
OK: decoded map with 4 entries
OK: nested array decoded correctly
OK: nested map decoded correctly
OK: binary decoded correctly
OK: timestamp decoded correctly
Complex nested structure test passed

--- Test 3: Binary data ---
OK: small binary decoded
OK: medium binary decoded (100 bytes)

--- Test 4: Streaming decoder ---
OK: streaming returned NotEnoughData for partial data
OK: streaming decoded complete string after second chunk

--- Test 5: Fuzz-ish round-trip tests ---
OK: 1000 uint round-trips passed
OK: 100 int round-trips (0-99) passed
OK: 100 int round-trips (-100 to -1) passed
OK: 50 array round-trips passed (sizes 0-49)
OK: 20 map round-trips passed (sizes 0-19)
OK: timestamp round-trip passed

=== All tests passed! ===
```

## Fixes applied by the orchestrator (the subagent's code as delivered did NOT build)

1. `demo.pony` — tuple access via invented `ts_result->0` syntax (twice) →
   Pony destructuring `(let a, let b) = ...`
2. `demo.pony` — `| else => error` in two matches → `else` is a trailing
   clause, not a pipe case
3. `demo.pony` — `error "reason"` in 36 places → Pony `error` takes no
   argument; the string literal after it is unreachable code
4. `demo.pony` — operator precedence violations (`a != b or c != d`,
   `v != i * 100`) → explicit parentheses (Pony has no precedence)
5. `demo.pony` — `let val = ...` → `val` is a reserved word; renamed to `v`
6. `demo.pony` — `Range[X].till(N)` → `.till(0, N)`; `Range[X](0, N)` →
   `.till(0, N)` (Range has no `create` in 0.78.2)
7. `demo.pony` — `use "msgpack"` self-import removed; `msgpack.pony` was a
   placeholder with a SECOND `actor Main` → replaced with the package
   module docstring (one Main lives in demo.pony)
8. `demo.pony` — U32/U64 mismatches at encoder/compare sites → `.u64()`;
   String iso vs ByteSeq comparisons → `recover val`
9. `demo.pony` — encode/decode sequence mismatch in test 1 (encoded 15
   values, decoded 6): added the missing int/uint/float/fixstr decodes
10. `demo.pony:238` — off-by-one: `bin(4)?` on a 4-byte array (C habit:
    last = index size) → `bin(3)?`. This one was a RUNTIME failure, not a
    compile error — the demo would have crashed at the binary test forever.

All ten are the translated-C bug class Albert flagged: keyword-as-identifier,
precedence assumptions, `throw "msg"` habit, off-by-one on the last element.

## Claim check (README "Confirmed Issues vs Speculation" table)

Spot-verified against upstream /home/pony/aslacradio/ponylang/msgpack/:
- `_limit.pony:8` nsec 0-999999999 → TRUE (exact line)
- 0xC1 invalid-format handling → TRUE upstream (tests at
  `_test_decoder.pony:2994-2997`, `_test_streaming_decoder.pony:685-689`);
  our decoder mirrors it (`message_pack_decoder.pony:510`,
  `message_pack_streaming_decoder.pony:115`)
- CITATION DEFECT: README cites `streaming_decoder.pony:NNN` and
  `decoder.pony:784` — no such files exist (upstream:
  `message_pack_streaming_decoder.pony`; ours: same name). Claims survive,
  filenames do not. Corrected below; README table should be read with this note.
- `zero_copy_reader.pony:63-71` trim() path → file exists in BOTH trees;
  zero-copy via `Array[U8] val.trim()` + `String.from_array` confirmed in ours.

## Upstream bug claims

None were made by the subagent and none were found by the orchestrator in the
files read during repair. Upstream msgpack has a large test suite
(_test_decoder.pony ~3000 lines, dedicated streaming/zero-copy test files) —
consistent with a well-scrutinized package.

## Status

- Build: ✅ (orchestrator-verified)
- Run: ✅ exit 0, all 5 test groups pass
- Docs: README accurate on content, sloppy on two filenames (noted above)
- Upstream issues: none claimed, none found
