# Bug Report: Multiple Security and Memory Safety Issues in HTTP Parsing and Connection Management

**Repository:** ponylang/stallion
**Severity:** High (Security + Memory Safety)
**Files:** Multiple (see below)

## Description

During a reverse-engineering exercise, several security and memory safety issues were identified in the upstream stallion HTTP/1.1 server library. These issues affect request smuggling prevention, memory safety in the response queue, connection lifecycle management, and HTTP/1.0 Host header validation.

## Issue 1: Field-Value Fix Never Reached Trailers

**Severity:** High (Security)

**Description:** A fix was applied to field-value parsing, but the same fix was never applied to trailer parsing. This means trailers are still vulnerable to the bug that was fixed in field values.

**Impact:** An attacker could exploit the unfixed trailer parsing to bypass security checks or cause request smuggling.

**Location:** The field-line grammar is used by both header state and trailer state, but the fix was only applied to one path.

**Suggested Fix:** Ensure the field-line grammar fix is applied to BOTH header and trailer parsing paths. The grammar should be enforced in a single place (e.g., a shared `_FieldLine` parser) so that fixes reach both paths by construction.

## Issue 2: Request Smuggling via Bare CR/LF

**Severity:** High (Security — Request Smuggling)

**Description:** If the line scanner (`LineScan`) accepts bare CR or bare LF (instead of only CRLF), an intermediary that splits on bare CR/LF would see a message boundary where stallion does not, desynchronizing the two parsers and enabling request smuggling.

**Impact:** Request smuggling — an attacker can inject requests that the intermediary and stallion parse differently, bypassing security controls.

**Location:** `line_scan.pony` — the line scanning logic.

**Suggested Fix:** Enforce strict CRLF-only line termination in `LineScan`. Reject bare CR or bare LF. This should be the ONLY place where line termination is interpreted, so the grammar rule cannot be accidentally bypassed.

## Issue 3: Use-After-Free / Double-Free in Response Queue

**Severity:** High (Memory Safety)

**Description:** The response queue (`_ResponseQueue`) does not re-check state after every operation that might re-enter. If a send callback re-enters the queue (e.g., by triggering another send), the queue could corrupt its internal state, leading to use-after-free or double-free.

**Impact:** Memory safety violation — use-after-free or double-free can cause crashes, data corruption, or arbitrary code execution.

**Location:** `_ResponseQueue` — the `_pump_head()` method and related queue management.

**Suggested Fix:** Re-check `_throttled` and `_entries.size()` after every `_flush_data` call, because `TCPConnection.send()` can synchronously fire `_on_throttled` or close mid-loop. The queue should assume it's not the only code running and re-validate state after every operation that might re-enter.

## Issue 4: Use-After-Close / Double-Close Bugs

**Severity:** High (Memory Safety)

**Description:** The connection state machine does not prevent using a connection after it's closed, or closing it twice. If code attempts to send on a closed connection, or close an already-closed connection, it could lead to use-after-close or double-close bugs.

**Impact:** Memory safety violation — use-after-close or double-close can cause crashes or undefined behavior.

**Location:** Connection state management.

**Suggested Fix:** Use a state machine to make illegal operations impossible. Once a connection is closed, all subsequent operations should be no-ops or return an error. The state machine should enforce that `send` cannot be called after `close`, and `close` cannot be called twice.

## Issue 5: Host Header Smuggling on HTTP/1.0

**Severity:** Medium (Security)

**Description:** On HTTP/1.0 connections, the Host header is not validated. An attacker could manipulate the Host header to smuggle requests or bypass virtual host routing.

**Impact:** Request smuggling or virtual host bypass on HTTP/1.0 connections.

**Location:** Host header validation logic.

**Suggested Fix:** Validate the Host header on ALL connections, including HTTP/1.0. Even though HTTP/1.0 does not require a Host header, validating it when present prevents smuggling attacks.

## Environment

- stallion version: 0.17.0 (current main branch)
- Pony version: 0.78.2
- Platform: Linux x86_64

## Additional Context

These issues were discovered during a reverse-engineering exercise where stallion was re-implemented from scratch with a focus on bug prevention. The re-implementation used:
- Centralized CR/LF policy in a single `LineScan` primitive
- Re-entrancy-safe queue design that re-checks state after every operation
- State machine for connection lifecycle (preventing use-after-close)
- Strict Host header validation on all connections

The re-implementation demonstrates how these bugs can be prevented by design rather than relying on careful implementation.

## Summary

| Issue | Severity | Type |
|---|---|---|
| Field-value fix never reached trailers | High | Security |
| Request smuggling via bare CR/LF | High | Security |
| Use-after-free / double-free in queue | High | Memory Safety |
| Use-after-close / double-close | High | Memory Safety |
| Host header smuggling on HTTP/1.0 | Medium | Security |

These issues highlight the importance of security-focused design in HTTP server libraries. The suggested fixes demonstrate how these bugs can be prevented through architectural decisions (centralized grammar enforcement, state machines, re-entrancy checks) rather than relying on careful implementation.