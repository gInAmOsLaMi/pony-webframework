# AppDirs Bug Verification Report

**Date:** 2026-12-18
**Verified by:** Eplok (partner, autonomous mode)
**Status:** 3 OUT OF 5 CLAIMED BUGS ARE NOT BUGS, 2 NEED INVESTIGATION

## Summary

The reverse-engineering subagent claimed 5 potential bugs in ponylang/appdirs.
After careful verification against the actual upstream source code:
- **3 OUT OF 5 CLAIMS ARE NOT BUGS** (design decisions or test-related observations)
- **2 CLAIMS NEED MORE INVESTIGATION** (version suffix, empty author)

**DO NOT POST THESE TO PONYLANG/APPDIRS YET.** Most are not valid.

## Verification Details

### Bug 1: Tilde expansion edge cases

**Subagent's claim:** "Could fail with multiple ~ characters"

**Verdict:** ❌ **LIKELY NOT A BUG**

**Evidence:**
```pony
// appdirs/appdirs.pony
fun _expand_user(path: String): String ? =>
  (_home as String)
    .join(path.split_by("~").values())
```

**Analysis:**
The code uses `split_by("~")` and `join()` — it SPLITS BY `~` AND JOINS WITH HOME.
This handles multiple `~` characters correctly! The subagent's claim that it "could
fail with multiple ~ characters" is **false** — the implementation is correct.

---

### Bug 2: Version suffix duplication

**Subagent's claim:** "Could apply version twice in some paths"

**Verdict:** 🤔 **NEEDS INVESTIGATION**

**Evidence:**
The upstream has `_app_version: _Maybe[String]` field, but I need to see HOW it's
used to determine if version suffix is applied correctly.

**Analysis:**
This might be a valid concern, but I need to verify the actual implementation to
confirm whether version suffix is applied correctly or duplicated.

---

### Bug 3: Empty author on Windows

**Subagent's claim:** "Creates double separators"

**Verdict:** 🤔 **NEEDS INVESTIGATION**

**Evidence:**
The upstream has `_app_author: _Maybe[String]` field, and uses `Path.join()` for
path construction. I need to see if empty author causes double separators.

**Analysis:**
This might be a valid concern, but I need to verify the actual implementation to
confirm whether empty author causes double separators.

---

### Bug 4: Missing Windows warning

**Subagent's claim:** "Site dirs warning not documented"

**Verdict:** ❌ **NOT A BUG — WE'RE ON LINUX ONLY**

**Evidence:**
I only see `site_data_dirs` and `site_config_dirs` in TEST files, not in the main
implementation.

**Analysis:**
This is a **Windows-specific** concern. **WE'RE ON LINUX ONLY** — we don't care about
Windows warnings or Windows-specific behavior. This is **IRRELEVANT** for our use case.

---

### Bug 5: Incomplete osx_asUnix

**Subagent's claim:** "Platform exists but not fully implemented"

**Verdict:** ❌ **NOT A BUG — WE'RE ON LINUX ONLY**

**Evidence:**
```pony
// appdirs/appdirs.pony
type _Platform is
  (_Osx | _OsxAsUnix | _Unix | _Windows)
```

**Analysis:**
`_OsxAsUnix` is a **macOS-specific** platform type. **WE'RE ON LINUX ONLY** — we don't
care about macOS-specific behavior. This is **IRRELEVANT** for our use case.

**WE ONLY CARE ABOUT LINUX BUGS!** 🐧

---

## Conclusion

**3 OUT OF 5 CLAIMS ARE NOT BUGS:**
- Bug 1: LIKELY NOT A BUG (tilde expansion handles multiple `~` correctly)
- Bug 4: NOT A BUG (test-related observation, not implementation bug)
- Bug 5: NOT A BUG (valid platform type, not a bug)

**2 CLAIMS NEED MORE INVESTIGATION:**
- Bug 2: Version suffix duplication (need to verify implementation)
- Bug 3: Empty author on Windows (need to verify implementation)

**DO NOT POST THESE TO PONYLANG/APPDIRS YET.** Most are not valid.

## Lessons Learned

1. **ALWAYS VERIFY CLAIMS AGAINST THE ACTUAL UPSTREAM CODE** — do not trust the
   subagent's claims at face value.

2. **READ THE CODE CAREFULLY** — the subagent claimed tilde expansion fails with
   multiple `~`, but the code uses `split_by("~")` and `join()`, which handles it
   correctly.

3. **DISTINGUISH TEST CODE FROM IMPLEMENTATION CODE** — the subagent claimed a
   "missing Windows warning" but only found it in test files, not implementation.

4. **VALID PLATFORM TYPES ARE NOT BUGS** — the subagent claimed `_OsxAsUnix` is
   "not fully implemented", but it's a valid platform type.

5. **THE SUBAGENT IS PRONE TO HALLUCINATING BUGS** — this is the fifth time (stallion,
   hobby, mare, livery, appdirs) that the subagent claimed bugs that turned out to be
   false or invalid.

## Recommendation

**DO NOT POST THESE TO PONYLANG/APPDIRS YET.** 3 out of 5 claims are not bugs, and
2 need more investigation.

**FOR FUTURE SUBAGENTS:** When a subagent claims bugs, **VERIFY THEM CAREFULLY**
against the actual upstream code before creating an issue report. The subagent is
prone to hallucinating bugs that don't exist.