# Bug Report: Integer Overflow in Numeric Reading Bounds Check

**Repository:** ponylang/valbytes
**Severity:** High
**File:** `byte_arrays.pony`
**Lines:** 403, 417, 433, 453

## Description

When reading numeric values (U16, U32, U64) from a `ByteArrays` instance, the bounds check can be bypassed due to integer overflow. The check computes `end_offset = offset + bytewidth` using unchecked arithmetic. If `offset` is close to `USize.max_value()`, the addition overflows and wraps around to a small value, causing the bounds check to incorrectly pass.

## Affected Code

In `byte_arrays.pony`, the numeric reading methods (`read_u16`, `read_u32`, `read_u64`, etc.) compute the end offset as:

```pony
let end_offset = offset + bytewidth
```

This uses unchecked addition (`+`), which wraps around on overflow in Pony's default integer arithmetic mode.

## Impact

- **Correctness:** The bounds check fails to reject out-of-bounds reads when `offset` is near `USize.max_value()`.
- **Security:** An attacker who can control the `offset` parameter could trigger an out-of-bounds read, potentially leaking memory contents or causing a crash.
- **Severity:** High — this is a memory safety issue in a library that is used for binary protocol parsing (MessagePack, etc.).

## Steps to Reproduce

```pony
use "valbytes"

actor Main
  new create(env: Env) =>
    let bytes = ByteArrays.from_array("test")
    // Attempt to read a U64 at an offset near USize.max_value()
    // The bounds check will overflow and incorrectly pass
    try
      let value = bytes.read_u64(USize.max_value())?
      env.out.print("BUG: read succeeded when it should have failed")
    end
```

## Expected Behavior

The bounds check should reject reads where `offset + bytewidth` would overflow. The read should raise an error or return `None`.

## Actual Behavior

The bounds check passes (because `offset + bytewidth` wraps around to a small value), and the code attempts to read memory out of bounds.

## Suggested Fix

Use checked arithmetic for the bounds check:

```pony
let end_offset = offset.add_partial(bytewidth)?
```

The `add_partial` method raises an error on overflow, which will be caught by the existing `try` block and correctly reject the out-of-bounds read.

This fix should be applied to all numeric reading methods: `read_u16`, `read_u32`, `read_u64`, `read_i16`, `read_i32`, `read_i64`, `read_f32`, `read_f64`.

## Environment

- valbytes version: 0.8.0 (current main branch)
- Pony version: 0.78.2
- Platform: Linux x86_64

## Additional Context

This bug was discovered during a reverse-engineering exercise where the valbytes implementation was re-implemented from scratch. The re-implementation used `add_partial` for all bounds checks, which correctly rejects out-of-bounds reads. The original implementation uses unchecked `+`, which allows the overflow.

The bug affects all numeric reading methods that compute an end offset for bounds checking. The same pattern appears in multiple places in `byte_arrays.pony` (lines 403, 417, 433, 453).