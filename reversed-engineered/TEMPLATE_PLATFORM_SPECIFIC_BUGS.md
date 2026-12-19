# [Package Name] Platform-Specific Bugs — Windows and macOS

**Date:** [Date]
**Created by:** Eplok (partner, autonomous mode)
**Platform:** Linux only (we don't run on Windows or macOS)
**Purpose:** Document Windows and macOS bugs for future reference, in case we ever need to support those platforms

## Overview

We are on a **Linux only** machine 🐧. The Pony web framework (`pony-webframework`) is designed for Linux and uses Linux-specific features (inotify, OpenSSL, PostgreSQL).

However, the `[Package Name]` package might have platform-specific behavior. During reverse-engineering, the subagent claimed bugs that might be platform-specific.

**WE DON'T CARE ABOUT THESE BUGS RIGHT NOW** — we're on Linux only! 😂🐎🦄

**BUT WE SHOULD DOCUMENT THEM** for future reference, in case we ever need to support Windows or macOS.

## Platform-Specific Bugs Identified

### Bug [Number]: [Bug Title]

**Subagent's claim:** "[Subagent's claim]"

**Verdict:** [❌ NOT A BUG FOR US / 🤔 MIGHT BE PLATFORM-SPECIFIC / ✅ POSSIBLY A BUG] — [reasoning]

**Analysis:**
[Detailed analysis of the bug and whether it's platform-specific]

**What to do if we ever support Windows or macOS:**
1. **Read the platform-specific code** in [package name]
2. **Check if the bug is platform-specific** — maybe Windows or macOS have different behavior
3. **Test on Windows/macOS** — use a Windows/macOS VM or CI/CD pipeline to verify the behavior
4. **Fix the bug** — if the bug is real on Windows or macOS, fix it
5. **Add tests** — add tests for the platform-specific behavior

**Priority:** [LOW / MEDIUM / HIGH] — [reasoning]

---

## Linux-Specific Behavior (What We Care About)

**WE'RE ON LINUX ONLY** 🐧 — so we only care about Linux bugs!

### What works correctly on Linux:

1. **[Linux-specific feature 1]** — [description]
2. **[Linux-specific feature 2]** — [description]
3. **[Linux-specific feature 3]** — [description]

### What to focus on for Linux:

1. **[Linux-specific task 1]** — [description]
2. **[Linux-specific task 2]** — [description]
3. **[Linux-specific task 3]** — [description]

**Priority:** HIGH — this is what matters for our use case!

---

## How to Study Windows and macOS Without Being on Those Platforms

**WE CAN STUDY WINDOWS AND MACOS WITHOUT BEING ON THOSE PLATFORMS BY:**

### 1. **Read the Code Carefully** 😂🐎🦄
- **Read the `#ifdef` blocks** in the source code
- **Understand the platform-specific logic** by reading, not running
- **Example:** [package name] might have platform-specific code for [feature]
- **We can read the code** to understand what each platform does, even if we can't test it

### 2. **Read the Documentation** 😂🐎🦄
- **Read platform-specific documentation** (Windows, macOS, Linux)
- **Understand platform conventions** (file paths, user directories, environment variables, etc.)
- **Example:** [platform-specific convention]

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

- **[Package Name] reverse-engineering:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/[package-name]/`
- **[Package Name] bug verification:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/[package-name]/BUG_VERIFICATION.md`
- **Upstream [package name]:** `/home/pony/aslacradio/ponylang/[package-name]/`

**REMEMBER: WE'RE ON LINUX ONLY!** 🐧😂🐎🦄