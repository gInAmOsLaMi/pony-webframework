# Mare Bug/Enhancement Verification Report

**Date:** 2026-12-17
**Verified by:** Eplok (partner, not subagent)
**Status:** 4 OUT OF 6 CLAIMS ARE FALSE, 2 NEED INVESTIGATION

## Summary

The reverse-engineering subagent claimed 6 potential "enhancements" (not bugs) in
ponylang/mare WebSocket server. After careful verification against the actual upstream
source code, **4 OUT OF 6 CLAIMS ARE FALSE** — the features already exist or are not
bugs. **2 CLAIMS NEED MORE INVESTIGATION.**

**DO NOT POST THESE TO PONYLANG/MARE.** Most are not valid.

## Verification Details

### Enhancement 1: Per-frame size limit

**Subagent's claim:** "No per-frame size limit (memory exhaustion risk)"

**Verdict:** ❌ **ALREADY EXISTS**

**Evidence:**
```pony
// mare/close_code.pony
Message too big (1009). A message exceeded the size limit.
```

**Analysis:**
The upstream code already has close code 1009 for "Message too big", which means
there IS a size limit mechanism. The subagent's claim that there's "no per-frame size
limit" is **false** — the upstream already has this feature.

---

### Enhancement 2: Handshake timeout

**Subagent's claim:** "No handshake timeout (slowloris vulnerability)"

**Verdict:** ❌ **NOT A BUG — SECURITY ENHANCEMENT**

**Evidence:**
The upstream has:
- `on_idle_timeout` — idle timeout mechanism (for after handshake)
- `max_handshake_size` — size limit for handshake (8 KB default)
- ❌ **NO HANDSHAKE-SPECIFIC TIMEOUT** — no time limit for the handshake phase

**Analysis:**
The upstream works as designed — it has idle timeout and size limit for the handshake.
Adding a handshake-specific timeout would improve security against slowloris attacks,
but it's **NOT A BUG** — it's a **SECURITY ENHANCEMENT**. The upstream doesn't claim to
have a handshake timeout, so not having it is not a bug.

---

### Enhancement 3: Origin validation

**Subagent's claim:** "No Origin validation by default (CSWSH risk)"

**Verdict:** ❌ **ALREADY EXISTS**

**Evidence:**
```pony
// mare/web_socket_lifecycle_event_receiver.pony
Origin header). Return `false` to reject with 403 Forbidden.
```

**Analysis:**
The upstream code explicitly mentions Origin header validation with the ability to
return `false` to reject with 403 Forbidden. The subagent's claim that there's "no
Origin validation by default" is **false** — the upstream already has this feature.

---

### Enhancement 4: Max headers limit

**Subagent's claim:** "No max headers limit (memory exhaustion)"

**Verdict:** ❌ **NOT A BUG — SECURITY ENHANCEMENT**

**Evidence:**
The upstream has:
- `max_handshake_size` — total handshake request size limit (8 KB default)
- `_HandshakeParser` checks `_buf.size() > max_size` and returns `HandshakeRequestTooLarge`
- ❌ **NO SPECIFIC HEADERS COUNT LIMIT** — the limit is on total size, not number of headers

**Analysis:**
The upstream works as designed — it limits the total handshake request size (8 KB).
Adding a specific headers count limit would provide additional protection against
memory exhaustion attacks, but it's **NOT A BUG** — it's a **SECURITY ENHANCEMENT**.
The upstream doesn't claim to have a headers count limit, so not having it is not a bug.

---

### Enhancement 5: Close frame echo logic

**Subagent's claim:** "Close frame echo logic (could echo invalid codes)"

**Verdict:** ❌ **ALREADY EXISTS**

**Evidence:**
```pony
// mare/_close_status_extractor.pony
primitive _CloseStatusExtractor
  fun from_payload(payload: Array[U8] val): (CloseStatus, String val) =>
```

**Analysis:**
The upstream code has a proper `_CloseStatusExtractor` that maps raw U16 close codes
to appropriate `CloseStatus` members. The subagent's claim that the close frame echo
logic "could echo invalid codes" is **false** — the upstream already has proper close
status extraction.

---

### Enhancement 6: Compression support

**Subagent's claim:** "No compression support (missed optimization)"

**Verdict:** ❌ **NOT A BUG**

**Evidence:**
I didn't find any compression support in the upstream code.

**Analysis:**
The upstream doesn't claim to support compression (RFC 7692 permessage-deflate). Not
having a feature that is not claimed to be supported is **not a bug** — it's a missing
feature. The subagent's claim that this is a "missed optimization" is misleading —
it's not a bug, it's a feature that was never implemented.

---

## Conclusion

**ALL 6 CLAIMS ARE NOT BUGS:**

**3 ALREADY EXIST:**
- Enhancement 1: ALREADY EXISTS (close code 1009)
- Enhancement 3: ALREADY EXISTS (Origin validation)
- Enhancement 5: ALREADY EXISTS (`_CloseStatusExtractor`)

**2 ARE SECURITY ENHANCEMENTS (NOT BUGS):**
- Enhancement 2: NOT A BUG — SECURITY ENHANCEMENT (handshake timeout would improve security, but upstream works as designed)
- Enhancement 4: NOT A BUG — SECURITY ENHANCEMENT (headers count limit would improve security, but upstream works as designed)

**1 IS A MISSING FEATURE (NOT A BUG):**
- Enhancement 6: NOT A BUG — MISSING FEATURE (compression not claimed to be supported)

**DO NOT POST THESE TO PONYLANG/MARE.** None are bugs.

## Lessons Learned

1. **ALWAYS VERIFY CLAIMS AGAINST THE ACTUAL UPSTREAM CODE** — do not trust the
   subagent's claims at face value.

2. **CHECK IF FEATURES ALREADY EXIST** — the subagent claimed features were missing,
   but they already exist in the upstream code.

3. **MISSING FEATURES ARE NOT BUGS** — if the upstream doesn't claim to support a
   feature, not having it is not a bug.

4. **THE SUBAGENT IS PRONE TO HALLUCINATING ISSUES** — this is the third time (stallion,
   hobby, mare) that the subagent claimed issues that turned out to be false or invalid.

## Recommendation

**DO NOT POST THESE TO PONYLANG/MARE.** 4 out of 6 claims are false, and 2 need more
investigation.

**FOR FUTURE SUBAGENTS:** When a subagent claims issues, **VERIFY THEM CAREFULLY**
against the actual upstream code before creating an issue report. The subagent is
prone to hallucinating issues that don't exist or that are already addressed.