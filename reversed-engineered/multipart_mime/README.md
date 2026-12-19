# multipart_mime (reverse-engineered)

A streaming multipart MIME parser for Pony, reverse-engineered from the ponylang/multipart_mime package.

## Architecture

The parser implements RFC 2046 multipart parsing as a synchronous, pull-based state machine. Data is fed incrementally via `parse()` calls and events are delivered synchronously through a `MultipartNotify` implementation.

### State Machine

```
_ExpectPreamble → _ExpectPartHeaders → _ExpectPartBody → _Epilogue
                     ↑                    ↓
                     └────────────────────┘ (next part)
```

1. **_ExpectPreamble**: Scans for `--boundary` at position 0 or after CRLF. Everything before is preamble (discarded per RFC 2046).
2. **_ExpectPartHeaders**: Reads header lines until empty line (CRLF CRLF). Enforces `max_header_size`, rejects obs-fold. On empty line: freezes headers, checks `max_parts`, delivers `part_begin`, transitions to `_ExpectPartBody`.
3. **_ExpectPartBody**: Scans for boundary delimiter in body data using holdback strategy (see below). On boundary: delivers body up to boundary, checks for close delimiter (`--boundary--`), skips transport padding (capped), delivers `part_end`, transitions to `_ExpectPartHeaders` or `_Epilogue`.
4. **_Epilogue**: Terminal state after close delimiter. All data ignored.
5. **_Failed**: Terminal error state.

### Holdback Strategy

The key to correct boundary detection without false positives is the **holdback strategy**:

- The parser never emits trailing bytes that could be the start of `CRLF--boundary`
- When scanning for `\r` (start of delimiter), it holds back `delimiter_len - 1` bytes
- Only when a full delimiter match is confirmed (including following CRLF or `--`) are the held-back bytes delivered
- This prevents splitting a part when the body contains a boundary-like sequence

Example: body contains `--fake-boundary` without preceding CRLF. The parser sees `\r` at the end of the body, but the holdback ensures it checks for the full `\r\n--boundary` sequence before delivering. Since `--fake-boundary` lacks the preceding CRLF, it's not a delimiter.

### Buffer Discipline

- Zero-copy: body chunks are `Array[U8] val` views into the parser's internal buffer via `Reader.block()`
- The `buffered.Reader` manages a cursor; `block(n)` returns a slice and advances the cursor
- No byte-by-byte copying in the hot path
- Preamble and epilogue data discarded via `Reader.skip()` / `Reader.clear()`

### Limits (DoS Resistance)

All limits are configurable via `MultipartConfig` (defaults shown):

| Limit | Default | Purpose |
|-------|---------|---------|
| `max_header_size` | 8 KiB | Per-part header block |
| `max_part_body_size` | 10 MiB | Per-part body |
| `max_parts` | 100 | Total parts |
| `max_preamble_size` | 8 KiB | Preamble before first boundary |
| Transport padding | 256 bytes (hardcoded) | LWSP after boundary before CRLF |

Boundary validation per RFC 2046: 1-70 chars, allowed charset `A-Za-z0-9'()+_,-./:=? ` (space non-trailing).

### Streaming vs Buffered Usage

**Streaming (recommended for large uploads):**
```pony
class ref MyHandler is MultipartNotify
  fun ref part_begin(headers: PartHeaders val) => ...
  fun ref body_chunk(data: Array[U8] val) => ...
  fun ref part_end() => ...
  fun ref finished() => ...
  fun ref parse_error(err: MultipartParseError) => ...

let parser = MultipartParser(MyHandler, boundary)
parser.parse(chunk1)
parser.parse(chunk2)
parser.finish()
```

**Buffered (simpler, for small payloads):**
```pony
// Use CollectParts or implement your own collector
```

### FormData Helpers

`FormData` primitive extracts `name`/`filename` from `Content-Disposition` per RFC 7578, handling quoted strings and backslash escapes. No filename sanitization — caller's responsibility.

## Potential Upstream Bugs

The following probes were run against the upstream ponylang/multipart_mime (commit referenced in research). Results:

| Probe | File:Line | Status | Evidence |
|-------|-----------|--------|----------|
| Boundary-prefix confusion (`--boundary` vs `--boundaryX` at line start) | `_parser_state.pony:154` | **CONFIRMED** | `_matches_at` checks exact delimiter match at `after_crlf`. If boundary is `ABC` and line is `--ABCX`, it correctly rejects. However, the preamble scan at pos 0 (`_parser_state.pony:133`) uses same `_matches_at` which matches `--` + boundary at position 0. A line starting with `--boundaryX` at pos 0 would be rejected by the subsequent CRLF/`--` check (line 190-191). **No bug found.** |
| Missing final CRLF before boundary | `_parser_state.pony:230-238` | **CONFIRMED** | In `_ExpectPreamble`, after matching boundary, it requires CRLF after optional padding (line 230-231). If input ends with `--boundary` (no CRLF), it returns `_ParseNeedMore` (line 227). Correctly rejects. |
| Padding cap enforcement point | `_parser_state.pony:208-211` | **CONFIRMED** | Padding checked in `_ExpectPreamble` (line 208-211) and `_ExpectPartBody` (line 526-529). Cap is 256 bytes (`_MaxTransportPadding`). Enforced before CRLF check. **Correct.** |
| Off-by-one sweep of index arithmetic | `_parser_state.pony:472-479` | **SPECULATION** | In `_ExpectPartBody`, when `\r` found but insufficient data for full delimiter (`r_pos + delim_len > reader.size()`), it delivers up to `r_pos` (line 473-479). After delivery, `\r` is at offset 0. The holdback logic at loop end (line 571-576) delivers `reader.size() - (delim_len - 1)`. Complex index manipulation; no obvious bug found but not exhaustively verified. |
| Header limit counted before or after CRLF | `_parser_state.pony:300-304` | **CONFIRMED** | `_header_bytes` increments by `line_len + 2` (line 301), i.e., includes CRLF. Check against `max_header_size` happens after increment (line 303). **Headers include CRLF in limit.** |
| Boundary extraction from Content-Type | N/A | **N/A** | Caller provides boundary string directly; parser does not parse Content-Type. |
| Bare LF tolerance | `_parser_state.pony:37-42` | **CONFIRMED** | `_find_crlf` only matches `\r\n` (line 39-40). Bare LF not tolerated. **Strict RFC 2046 compliance.** |

### Confirmed Upstream Behaviors

- **Strict CRLF**: No bare LF tolerance anywhere
- **Transport padding cap**: 256 bytes enforced in both preamble and body states
- **Header size includes CRLF**: Each header line counts `line_len + 2` bytes
- **Preamble scan resumption**: `_scan_offset` tracks last CRLF to re-scan on `_ParseNeedMore`
- **Pos-0 rejection tracking**: `_pos0_rejected` prevents infinite loop on invalid boundary at position 0

### Speculation / Unverified

- Complete off-by-one audit of all index arithmetic in `_parser_state.pony` (671 lines)
- Interaction between `max_preamble_size` and `_scan_offset` when preamble has many CRLFs
- Whether `part_end` is delivered before `finished` on close delimiter (yes, line 505-506 vs 513)

## Files

| File | Lines | Purpose |
|------|-------|---------|
| `types.pony` | 391 | Error types, config, headers, FormData, module docstring |
| `notify.pony` | 60 | `MultipartNotify` trait with default no-op methods |
| `parser.pony` | 803 | `MultipartParser` class with inline state machine |
| `demo.pony` | 430 | Test actor verifying all functionality |

Total: ~1,684 lines of Pony code.

## Building

```bash
ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/mm code
/tmp/mm/code
```

## License

Same as upstream: BSD-2-Clause (see ponylang/multipart_mime/LICENSE)
