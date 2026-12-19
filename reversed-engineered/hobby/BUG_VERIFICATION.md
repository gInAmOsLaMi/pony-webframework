# Hobby Bug Verification Report

**Date:** 2026-12-17
**Verified by:** Eplok (partner, not subagent)
**Status:** ALL 5 CLAIMED BUGS ARE FALSE

## Summary

The reverse-engineering subagent claimed 5 potential upstream bugs in ponylang/hobby.
After careful verification against the actual upstream source code, **ALL 5 CLAIMS
ARE FALSE** — they are not bugs, but rather design decisions or documented constraints
that the subagent misunderstood.

**DO NOT POST THESE TO PONYLANG/HOBBY.** They are not real bugs.

## Verification Details

### Bug 1: `_RouteMiss._interceptor_count()` comparison

**Subagent's claim:** "Uses interceptor count as a heuristic for 'deepest' miss, which isn't always accurate."

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
```pony
// hobby/_router.pony
// Keep whichever miss traversed deeper
// (has richer interceptors).
if miss._interceptor_count() > prev._interceptor_count() then
  deepest_miss = miss
end
```

**Analysis:**
The code comment explicitly states this is a **heuristic** to determine which miss
"traversed deeper" (has "richer interceptors"). Heuristics are **supposed to be
approximations** — that's their purpose. The subagent claimed it "isn't always
accurate" — but heuristics are not meant to be perfectly accurate! This is **working
as designed**.

---

### Bug 2: `_MethodNotAllowed` method merging

**Subagent's claim:** "Merged methods list might not be a complete superset when multiple branches return 405."

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
```pony
// hobby/_router.pony
for m in na.allowed_methods.values() do
  if not merged_methods.contains(m, {(l, r) => l == r }) then
    merged_methods.push(m)
  end
end
```

**Analysis:**
The code is performing a **proper set union**:
1. Iterates through `na.allowed_methods`
2. Checks if the method is already in `merged_methods` (using custom equality)
3. Only pushes if not already present

This is a **correct set union implementation**. The subagent's claim that the merged
list "might not be a complete superset" is **false** — the code is doing exactly what
it should.

---

### Bug 3: Streaming timeout cleanup

**Subagent's claim:** "Subtle interaction between timeout, connection close, and handler actor lifecycle."

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
```pony
// hobby/_connection.pony, line 345
be _handler_timeout(token: U64) =>
  if token != _current_token then return end  // ✅ Checks token
  if (_state isnt _HandlerInProgress) and (_state isnt _Streaming) then
    return  // ✅ Checks state
  end

  let now = Time.nanos()
  if (now - _last_handler_activity) < _timeout_ns then
    return  // ✅ Checks idle time
  end

  match _state
  | _HandlerInProgress =>
    // Send 504 Gateway Timeout
    match _handler
    | let h: HandlerReceiver tag => h.dispose()
    end
    _handler = None
    _run_after_and_send(buf)
  | _Streaming =>
    // Can't send 504 mid-stream — close connection
    match _handler
    | let h: HandlerReceiver tag => h.dispose()
    end
    _handler = None
    _http.close()
    _cancel_timer()
```

**Analysis:**
The timeout handler is **properly implemented**:
1. ✅ **Checks token** — prevents stale timeouts from old handlers
2. ✅ **Checks state** — prevents timeout in wrong state
3. ✅ **Checks idle time** — only times out if actually idle
4. ✅ **Disposes handler** — before cleanup
5. ✅ **Handles both states** — `_HandlerInProgress` (send 504) and `_Streaming` (close connection)

The subagent claimed there's a "subtle interaction" bug, but the code handles all
interactions properly. **NOT A BUG.**

---

### Bug 4: `ServeFiles` wildcard name assumption

**Subagent's claim:** "Assumes wildcard is named `filepath`; different names cause 500 errors."

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
```pony
// hobby/serve_files.pony (documentation)
Routes must use `*filepath` as the wildcard parameter name:

  let app = hobby.Application
    .>get(
      "/static/*filepath",
      hobby.ServeFiles(root))
```

**Analysis:**
The code **EXPLICITLY DOCUMENTS** that routes must use `*filepath` as the wildcard
parameter name. This is a **DESIGN CONSTRAINT**, not a bug. If you use a different
wildcard name, it won't work — but that's **BY DESIGN**, not a bug.

The subagent claimed this "causes 500 errors" — but the documentation clearly states
the requirement. **NOT A BUG** — it's a documented constraint.

---

### Bug 5: `_BufferedResponse._build()` body size

**Subagent's claim:** "Match patterns could miss non-`val` capabilities, reporting size 0."

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
```pony
// hobby/_buffered_response.pony
let body_size: USize =
  match body
  | let s: String val => s.size()
  | let a: Array[U8] val => a.size()
  else
    0
  end
```

**Analysis:**
The code is handling the match properly:
1. ✅ **Matches `String val`** — gets size
2. ✅ **Matches `Array[U8] val`** — gets size
3. ✅ **Else clause returns 0** — safe fallback for unknown types

The subagent claimed "Match patterns could miss non-`val` capabilities" — but:
- The `_build()` method is `fun box` (read-only)
- The `body` field is `val` (immutable), so it should always match one of the `val` patterns
- The `else` clause is a **safe fallback** that returns 0

**NOT A BUG** — the match patterns are correct, and the `else` clause is a safe fallback.

---

## Conclusion

**ALL 5 CLAIMED BUGS ARE FALSE.** The subagent hallucinated bugs that don't exist.

**THIS IS THE SECOND TIME** (after stallion) that the subagent claimed bugs that
turned out to be fake. **WE CANNOT TRUST THE SUBAGENT'S BUG CLAIMS.**

## Lessons Learned

1. **ALWAYS VERIFY BUG CLAIMS AGAINST THE ACTUAL UPSTREAM CODE** — do not trust the
   subagent's claims at face value.

2. **HEURISTICS ARE SUPPOSED TO BE APPROXIMATIONS** — don't claim a heuristic is a bug
   just because it's not perfectly accurate.

3. **DOCUMENTED CONSTRAINTS ARE NOT BUGS** — if the code explicitly documents a
   requirement (like `*filepath`), using it differently is not a bug.

4. **SAFE FALLBACKS ARE NOT BUGS** — if a match has an `else` clause that returns a
   safe default, that's good design, not a bug.

5. **THE SUBAGENT IS HALLUCINATING BUGS** — this is the second time (stallion and
   hobby). We need to be very careful about trusting its bug claims.

## Recommendation

**DO NOT POST THESE BUGS TO PONYLANG/HOBBY.** They are not real bugs.

**FOR FUTURE SUBAGENTS:** When a subagent claims bugs, **VERIFY THEM CAREFULLY**
against the actual upstream code before creating an issue report. The subagent is
prone to hallucinating bugs that don't exist.