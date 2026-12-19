# MessagePack Implementation for Pony Web Framework

This is a reverse-engineered re-implementation of the `ponylang/msgpack` package, tailored for integration into the pony-webframework.

## Version

Based on upstream `ponylang/msgpack` version 0.8.0.

## What is MessagePack?

MessagePack is an efficient binary serialization format. It allows you to encode structured data into a compact binary representation, similar to JSON but faster and smaller.

Key characteristics:
- **Binary format**: More compact than JSON/text formats
- **Cross-language**: Supported in many languages
- **Type-aware**: Preserves type information (ints, floats, timestamps)
- **Streaming-capable**: Good for incremental data processing

## Upstream Architecture

### File Organization

The upstream implementation in `/home/pony/aslacradio/ponylang/msgpack/msgpack/` consists of:

```
msgpack/
├── msgpack.pony              (package entry point - re-exports)
├── message_pack_types.pony   (MessageType, limits, error primitives)
├── message_pack_encoder.pony (MessagePackEncoder primitive)
├── message_pack_decoder.pony (MessagePackDecoder primitive)
├── message_pack_zero_copy_decoder.pony (zero-copy variant)
├── message_pack_streaming_decoder.pony (streaming-safe decoder)
├── zero_copy_reader.pony     (zero-copy buffer reader)
├── message_pack_decode_limits.pony (DoS protection limits)
├── _format_name.pony         (raw format byte constants)
├── _limit.pony               (encoding limits)
├── _size.pony                (extension sizes)
├── _unreachable.pony         (panic helper)
└── message_pack_validate_utf8.pony (UTF-8 validation)
```

### Core Types

- `MessagePackArray` / `MessagePackMap` - Header objects for container types
- `MessagePackTimestamp` - (sec: I64, nsec: U32)
- `MessagePackExt` - User-defined extension types
- `MessagePackDecodeLimits` - DoS protection configuration

### Result Types

```pony
type DecodeResult is
  ( MessagePackValue
  | NotEnoughData
  | InvalidData
  | InvalidUtf8
  | LimitExceeded )

type SkipResult is
  ( None
  | NotEnoughData
  | InvalidData
  | LimitExceeded )
```

## Buffer-Handling Design

### The Zero-Copy Strategy

The upstream implementation uses a sophisticated zero-copy buffer strategy via `ZeroCopyReader`:

**Key Insight**: `block(len).trim(offset, offset+len)` creates a `val` view without copying.

#### Upstream ZeroCopyReader (lines zero_copy_reader.pony:23-76)

```pony
class ZeroCopyReader
  embed _chunks: Array[(Array[U8] val, USize)]
  var _available: USize = 0
```

**Buffer storage**: Array of (data, offset) tuples. Each append holds a `val` reference.

**append()**: Takes ownership via `val` reference - NO COPY

**block()**: Returns `Array[U8] val` that may be a zero-copy view:
```pony
// Fast path: zero-copy via trim()
let result = data.trim(offset, offset + len)

// Slow path: spans chunks, must copy
let result = _block_copy(len)?
```

**String construction**: `String.from_array(b.block(len)?)` shares the underlying array for strings.

### Downstream Buffer Transfer

Upstream encoder → Reader transfer:
```pony
// Encode into Writer
let w: Writer ref = Writer
MessagePackEncoder.str(w, "hello")?

// Transfer chunks via append - no copy!
for bs in w.done().values() do
  r.append(bs)
end

// Decode with zero-copy
let s = MessagePackZeroCopyDecoder.str(r)?  // String val shares memory
```

### Streaming Safety

`MessagePackStreamingDecoder` provides streaming-safe decoding:

1. **Peek before consume**: Reads format byte and length fields before any data consumption
2. **Size validation**: Checks limits BEFORE allocating or consuming
3. **NotEnoughData semantics**: If data is incomplete, returns `NotEnoughData` with ZERO bytes consumed

Critical pattern in `_decode_str()` (line streaming_decoder.pony:542-595):
```pony
// First peek at length
let data_len = _reader.peek_u32_be(1)?.usize()

// Then check against limit BEFORE consuming
if data_len > _limits.max_str_len then
  return LimitExceeded
end

// Only then consume
let s = MessagePackZeroCopyDecoder.str_32(_reader)?
```

## Design Decision Table

| Aspect | Upstream Strategy | Our Framework Adoption |
|--------|------------------|----------------------|
| Integer encoding | Compact auto-select | Adopt: `uint()`, `int()` auto-choose |
| String encoding | str/str_8/str_16/str_32 | Adopt: same family, auto-select via `str()` |
| Binary encoding | bin/bin_8/bin_16/bin_32 | Adopt: same family |
| Array encoding | fixarray/array_16/array_32 | Adopt: auto-select |
| Map encoding | fixmap/map_16/map_32 | Adopt: auto-select |
| Timestamp | 3 formats (32/64/96) | Adopt: full support |
| UTF-8 validation | Opt-in via validate_utf8 flag | Adopt: opt-in |
| DoS protection | MessagePackDecodeLimits | Adopt: default conservative limits |
| Streaming decode | MessagePackStreamingDecoder | Adopt: for network I/O |
| Zero-copy decode | MessagePackZeroCopyDecoder | Adopt: for internal buffers |
| Reader type | buffered.Reader or ZeroCopyReader | Framework uses buffered.Reader |

## Bug-Prevention Insights

### 1. Length Fields from Untrusted Input

**Risk**: Malicious payload claims enormous size for variable-length values.

**Upstream mitigation** (message_pack_streaming_decoder.pony:520-525):
```pony
let data_len = fb.usize() and _Limit.fixstr()
if data_len > _limits.max_str_len then
  return LimitExceeded  // BEFORE anything is consumed
end
if _reader.size() < (1 + data_len) then
  return NotEnoughData
end
```

### 2. Allocation-before-bounds-check

**Risk**: Allocate memory based on untrusted length field, then check bounds.

**Upstream mitigation**: Peek length, check limit, THEN decode:
```pony
let data_len: USize = try
  if fb == _FormatName.str_8() then
    _reader.peek_u8(1)?.usize()  // peek, don't consume
  // ...
end

if data_len > _limits.max_str_len then
  return LimitExceeded  // reject before allocation
end

// Only now decode (which allocates)
let s = MessagePackZeroCopyDecoder.str_8(_reader)?
```

### 3. Integer Width Confusion

**Risk**: Decoding to wrong integer type.

**Upstream approach**: Compact methods auto-detect format:
- `uint()` peeks format byte to decide uint_8/16/32/64
- `int()` handles int family and uint (positive values use unsigned formats)

### 4. Container Amplification

**Risk**: Deeply nested containers cause stack overflow or memory exhaustion.

**Upstream mitigation** (message_pack_decode_limits.pony:40):
```pony
max_depth': USize = 512

// In decoder (streaming_decoder.pony:654-658):
if _stack.size() >= _limits.max_depth then
  return LimitExceeded
end
```

### 5. String.from_array vs String.from_iso_array

**Key difference**:
- `String.from_array(arr: Array[U8] val)` - creates String sharing the array
- `String.from_iso_array(arr: Array[U8] iso^)` - same but requires owned array

Upstream decoder.pony uses `from_iso_array` (returns iso^), zero-copy decoder uses `from_array` (returns val).

## Confirmed Issues vs Speculation

| Issue | Status | Evidence |
|-------|--------|----------|
| Zero-copy works correctly | CONFIRMED | `zero_copy_reader.pony:63-71` — `trim()` view path when bytes are in one chunk, copy fallback when spanning chunks |
| Streaming decoder never corrupts reader | CONFIRMED | `message_pack_streaming_decoder.pony:10-12,73,125-128` — peeks format byte + length before consuming; `NotEnoughData` returns with zero bytes consumed |
| LimitExceeded doesn't consume bytes | CONFIRMED | `message_pack_streaming_decoder.pony:20,112-113` — peek-then-reject on oversized/over-deep values |
| Timestamp nsec range is 0-999999999 | CONFIRMED | upstream `_limit.pony:8`; encoder rejects nsec > limit before writing |
| 0xC1 is invalid format byte | CONFIRMED | upstream tests `_test_decoder.pony:2994-2997`, `_test_streaming_decoder.pony:685-689`; our decoder mirrors it at `message_pack_decoder.pony:510` |

> Citation note (orchestrator, 2026-12-19): the original table cited
> `streaming_decoder.pony` / `decoder.pony` / `encoder.pony` — those exact
> filenames do not exist in either tree. Real names are
> `message_pack_streaming_decoder.pony`, `message_pack_decoder.pony`,
> `message_pack_encoder.pony`. Claims verified true; filenames corrected above.

## Framework Integration Points

### Web Application Binary Data

```pony
// HTTP response body as MessagePack
let w: Writer ref = Writer
MessagePackEncoder.map(w, 2)
MessagePackEncoder.str(w, "status")?
MessagePackEncoder.str(w, "ok")?
MessagePackEncoder.str(w, "data")?
// encode binary response body...
```

### PostgreSQL Binary Protocol

MessagePack's binary encoding is compatible with PostgreSQL's binary protocol format for efficient data exchange.

## Usage Pattern for Framework

```pony
// Encoding (server-side)
let w: Writer ref = Writer
MessagePackEncoder.array(w, elements.size())
for elem in elements.values() do
  encode_element(w, elem)
end

let encoded = collect_bytes(w.done().values())
// Write to network connection

// Decoding (client-side)
let sd = MessagePackStreamingDecoder(MessagePackDecodeLimits())
sd.append(chunk)
match sd.next()
| let v: MessagePackValue => // process
| NotEnoughData => // append more chunks
| LimitExceeded => // reject
| InvalidData => // close connection
end
```

## References

- MessagePack Spec: https://github.com/msgpack/msgpack/blob/master/spec.md
- Upstream Repository: https://github.com/ponylang/msgpack
- Pony Buffered Package: `use "buffered"`