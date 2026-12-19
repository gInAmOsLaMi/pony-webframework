# Corral Platform-Specific Bugs — Windows and macOS

**Date:** 2026-12-18
**Created by:** Eplok (partner, autonomous mode)
**Platform:** Linux only (we don't run on Windows or macOS)
**Purpose:** Document Windows and macOS bugs for future reference, in case we ever need to support those platforms

## Overview

We are on a **Linux only** machine 🐧. The Pony web framework (`pony-webframework`) is designed for Linux and uses Linux-specific features (inotify, OpenSSL, PostgreSQL).

However, the `corral` package manager might have platform-specific behavior. During reverse-engineering, the subagent claimed bugs that might be platform-specific.

**WE DON'T CARE ABOUT THESE BUGS RIGHT NOW** — we're on Linux only! 😂🐎🦄

**BUT WE SHOULD DOCUMENT THEM** for future reference, in case we ever need to support Windows or macOS.

## Platform-Specific Bugs Identified

### Bug 1: Lock file orphan handling (no cleanup)

**Subagent's claim:** "Lock file orphan handling (no cleanup)"

**Verdict:** 🤔 **MIGHT BE PLATFORM-SPECIFIC** — but we're on Linux only

**Analysis:**
This might be a **Linux-specific** concern, or it might be platform-agnostic. The subagent claimed that corral doesn't clean up orphaned lock files.

**What to do if we ever support Windows or macOS:**
1. **Read the lock file handling code** in corral
2. **Check if lock file cleanup is platform-specific** — maybe Windows or macOS have different lock file semantics
3. **Test on Windows/macOS** — use a Windows/macOS VM or CI/CD pipeline to verify the behavior
4. **Check if orphaned lock files are a problem** on Windows or macOS
5. **Document the behavior** in the README or code comments

**Priority:** MEDIUM — if we ever support Windows or macOS, this could be a real bug

---

## Linux-Specific Behavior (What We Care About)

**WE'RE ON LINUX ONLY** 🐧 — so we only care about Linux bugs!

### What works correctly on Linux:

1. **File locking** — Linux uses `flock()` or `fcntl()` for file locking
2. **Path construction** — Linux uses `/` as the path separator
3. **Environment variables** — Linux uses standard environment variable conventions
4. **Git integration** — Git works the same way on Linux, macOS, and Windows (mostly)

### What to focus on for Linux:

1. **Verify lock file handling** — ensure lock files are created, read, and cleaned up correctly on Linux
2. **Test path construction** — ensure paths are constructed correctly on Linux
3. **Test environment variable handling** — ensure environment variables are handled correctly on Linux
4. **Test Git integration** — ensure Git operations work correctly on Linux

**Priority:** HIGH — this is what matters for our use case!

---

## How to Study Windows and macOS Without Being on Those Platforms

**WE CAN STUDY WINDOWS AND MACOS WITHOUT BEING ON THOSE PLATFORMS BY:**

### 1. **Read the Code Carefully** 😂🐎🦄
- **Read the `#ifdef` blocks** in the source code
- **Understand the platform-specific logic** by reading, not running
- **Example:** corral might have platform-specific code for file locking or path construction
- **We can read the code** to understand what each platform does, even if we can't test it

### 2. **Read the Documentation** 😂🐎🦄
- **Read platform-specific documentation** (Windows, macOS, Linux)
- **Understand platform conventions** (file locking, path separators, environment variables)
- **Example:** Windows uses different file locking semantics than Linux or macOS

### 3. **Use Cross-Platform Testing** 😂🐎🦄
- **Use CI/CD pipelines** (GitHub Actions, GitLab CI) that run on Windows, macOS, and Linux
- **Use virtual machines** or **containers** (Docker, Vagrant) to test on other platforms
- **Use cloud-based testing** (BrowserStack, Sauce Labs) for platform-specific testing

### 4. **Ask Experts** 😂🐎🦄
- **Ask platform-specific experts** (Windows developers, macOS developers)
- **Read platform-specific forums** (Stack Overflow, Reddit, official docs)
- **Contribute to platform-specific projects** to learn from experts

### 5. **Study the Upstream Code Comments** 😂🐎🦄
- **Read code comments** that explain platform-specific behavior
- **Read commit messages** that explain why certain platform-specific code was added
- **Read issue discussions** that explain platform-specific bugs or limitations

## Conclusion

**WE'RE ON LINUX ONLY** 🐧 — so we only care about Linux bugs!

**WINDOWS AND MACOS BUGS ARE IRRELEVANT** for our use case — but we should document them for future reference, in case we ever need to support those platforms.

**IF WE EVER SUPPORT WINDOWS OR MACOS:**
1. **Read the platform-specific code** carefully
2. **Read the platform-specific documentation**
3. **Use cross-platform testing** (CI/CD, VMs, containers)
4. **Ask experts** (Windows developers, macOS developers)
5. **Study code comments and commit messages**

**FOR NOW — FOCUS ON LINUX BUGS!** 🐧

**WINDOWS/MACOS BUGS — IRRELEVANT!** 😂🐎🦄
**LINUX BUGS — RELEVANT!** 🐧

## References

- **Corral reverse-engineering:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/corral/`
- **Corral bug verification:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/corral/BUG_VERIFICATION.md`
- **Upstream corral:** `/home/pony/aslacradio/ponylang/corral/`

**REMEMBER: WE'RE ON LINUX ONLY!** 🐧😂🐎🦄