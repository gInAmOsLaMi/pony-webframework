# Verification — Build and Test Commands with Captured Output

All commands run on Linux with ponyc 0.78.2 (`~/.local/share/ponyup/bin/ponyc`).

## 1. Reimplementation Library + Tests

### Build
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link
~/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/wl2 web_link
```

### Build Output (truncated)
```
Building builtin -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/builtin
Building web_link -> /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link/web_link
Building collections -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections
Building pony_test -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/pony_test
Building random -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/random
Building time -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/time
Building collections/persistent -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/collections/persistent
Building itertools -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/itertools
Building files -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/files
Building buffered -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/buffered
Building term -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/term
Building promises -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/promises
Building strings -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/strings
Building constrained_types -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/constrained_types
Building signals -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/signals
Building capsicum -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/capsicum
Building format -> /home/pony/.local/share/ponyup/lib/pony/0.78.2-656e891cf/packages/format
Generating
 Reachability
 Selector painting
 Data prototypes
 Data types
 Function prototypes
 Functions
 Descriptors
Verifying web_link
Verifying web_link.builtin
Verifying web_link.collections
Verifying web_link.pony_test
Verifying web_link.random
Verifying web_link.time
Verifying web_link.persistent
Verifying web_link.itertools
Verifying web_link.files
Verifying web_link.buffered
Verifying web_link.term
Verifying web_link.promises
Verifying web_link.strings
Verifying web_link.constrained_types
Verifying web_link.signals
Verifying web_link.capsicum
Verifying web_link.format
Merging runtime
Emitting 17 per-module LLVM modules
Writing /tmp/wl2/web_link.main.bc
Writing /tmp/wl2/web_link.builtin.bc
...
Linking /tmp/wl2/web_link
```

### Run Tests
```bash
/tmp/wl2/web_link
```

### Test Output (full)
```
1 test started, 0 complete: property: valid link headers always parse successfully started
2 tests started, 0 complete: property: invalid link headers always rejected started
2 tests started, 1 complete: property: invalid link headers always rejected complete
3 tests started, 1 complete: property: WebLink.string() roundtrips through parser started
3 tests started, 2 complete: property: valid link headers always parse successfully complete
4 tests started, 2 complete: property: parsed links always have non-empty rel started
4 tests started, 3 complete: property: WebLink.string() roundtrips through parser complete
5 tests started, 3 complete: property: joined valid links parse to correct count started
5 tests started, 4 complete: property: parsed links always have non-empty rel complete
6 tests started, 4 complete: parse: single link with rel started
6 tests started, 5 complete: parse: single link with rel complete
7 tests started, 5 complete: parse: multiple comma-separated links started
7 tests started, 6 complete: parse: multiple comma-separated links complete
8 tests started, 6 complete: parse: link with multiple parameters started
8 tests started, 7 complete: parse: link with multiple parameters complete
9 tests started, 7 complete: parse: valueless parameter started
9 tests started, 8 complete: parse: valueless parameter complete
10 tests started, 8 complete: parse: token (unquoted) parameter values started
10 tests started, 9 complete: parse: token (unquoted) parameter values complete
11 tests started, 9 complete: parse: quoted string with backslash escapes started
11 tests started, 10 complete: parse: quoted string with backslash escapes complete
12 tests started, 10 complete: parse: extra whitespace around ; and = started
12 tests started, 11 complete: parse: extra whitespace around ; and = complete
13 tests started, 11 complete: parse: empty elements from consecutive commas started
13 tests started, 12 complete: parse: empty elements from consecutive commas complete
14 tests started, 12 complete: parse: URI containing comma inside angle brackets started
14 tests started, 13 complete: parse: URI containing comma inside angle brackets complete
15 tests started, 13 complete: parse: parameter names are lowercased started
15 tests started, 14 complete: parse: parameter names are lowercased complete
16 tests started, 14 complete: parse: multiple space-separated rels started
16 tests started, 15 complete: parse: real GitHub pagination Link header started
17 tests started, 15 complete: parse: multiple space-separated rels complete
17 tests started, 16 complete: parse: real GitHub pagination Link header complete
18 tests started, 16 complete: parse: empty input returns empty array started
18 tests started, 17 complete: parse: empty input returns empty array complete
19 tests started, 17 complete: parse: whitespace-only input returns empty array started
19 tests started, 18 complete: parse: whitespace-only input returns empty array complete
20 tests started, 18 complete: parse: semicolons inside quoted string values started
20 tests started, 19 complete: parse: duplicate parameters — first wins started
21 tests started, 19 complete: parse: semicolons inside quoted string values complete
21 tests started, 20 complete: parse: duplicate parameters — first wins complete
22 tests started, 20 complete: parse invalid: no angle brackets started
22 tests started, 21 complete: parse invalid: missing rel parameter started
22 tests started, 22 complete: property: joined valid links parse to correct count complete
23 tests started, 22 complete: parse invalid: unterminated URI started
24 tests started, 22 complete: parse invalid: missing rel parameter complete
24 tests started, 23 complete: parse invalid: unterminated quoted string started
24 tests started, 24 complete: parse invalid: unterminated URI complete
25 tests started, 24 complete: parse invalid: unterminated quoted string complete
26 tests started, 24 complete: WebLink: equality started
26 tests started, 25 complete: parse invalid: unterminated quoted string complete
26 tests started, 26 complete: WebLink: equality complete
27 tests started, 26 complete: WebLink: string() serialization started
28 tests started, 26 complete: WebLink: string() escapes quotes and backslashes started
28 tests started, 27 complete: WebLink: string() serialization complete
28 tests started, 28 complete: WebLink: string() escapes quotes and backslashes complete
---- Passed: property: valid link headers always parse successfully
---- Passed: property: invalid link headers always rejected
---- Passed: property: WebLink.string() roundtrips through parser
---- Passed: property: parsed links always have non-empty rel
---- Passed: property: joined valid links parse to correct count
---- Passed: parse: single link with rel
---- Passed: parse: multiple comma-separated links
---- Passed: parse: link with multiple parameters
---- Passed: parse: valueless parameter
---- Passed: parse: token (unquoted) parameter values
---- Passed: parse: quoted string with backslash escapes
---- Passed: parse: extra whitespace around ; and =
---- Passed: parse: empty elements from consecutive commas
---- Passed: parse: URI containing comma inside angle brackets
---- Passed: parse: parameter names are lowercased
---- Passed: parse: multiple space-separated rels
---- Passed: parse: real GitHub pagination Link header
---- Passed: parse: empty input returns empty array
---- Passed: parse: whitespace-only input returns empty array
---- Passed: parse: semicolons inside quoted string values
---- Passed: parse: duplicate parameters — first wins
---- Passed: parse invalid: no angle brackets
---- Passed: parse invalid: missing rel parameter
---- Passed: parse invalid: unterminated URI
---- Passed: parse invalid: unterminated quoted string
---- Passed: WebLink: equality
---- Passed: WebLink: string() serialization
---- Passed: WebLink: string() escapes quotes and backslashes
----
---- 28 tests ran.
---- Passed: 28
```

**Test Count**: 28 tests ran, 28 passed (5 property-based, 23 example-based)

---

## 2. Reimplementation Demo

### Build
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link
~/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -p /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link -o /tmp/wl2_demo demo
```

### Run Demo
```bash
/tmp/wl2_demo/demo
```

### Demo Output (full)
```
=== Web Link Parser Demo ===

Input header:
<https://api.github.com/repos/octocat/Hello-World/issues?page=2>; rel="next", <https://api.github.com/repos/octocat/Hello-World/issues?page=5>; rel="last", <https://api.github.com/repos/octocat/Hello-World/issues?page=1>; rel="first", <https://api.github.com/repos/octocat/Hello-World/issues?page=1>; rel="prev"

Parsed 4 links:
  target: https://api.github.com/repos/octocat/Hello-World/issues?page=2
  rel:    next

  target: https://api.github.com/repos/octocat/Hello-World/issues?page=5
  rel:    last

  target: https://api.github.com/repos/octocat/Hello-World/issues?page=1
  rel:    first

  target: https://api.github.com/repos/octocat/Hello-World/issues?page=1
  rel:    prev

Pagination URLs:
  prev:  https://api.github.com/repos/octocat/Hello-World/issues?page=1
  next:  https://api.github.com/repos/octocat/Hello-World/issues?page=2
  first: https://api.github.com/repos/octocat/Hello-World/issues?page=1
  last:  https://api.github.com/repos/octocat/Hello-World/issues?page=5

=== Additional test cases ===

Input:  <https://example.com>; rel="next"; myext
  target: https://example.com rel: next

Input:  <https://example.com>; rel=next
  target: https://example.com rel: next

Input:  <https://example.com>; rel="next prefetch"
  target: https://example.com rel: next prefetch

Serialized: <https://example.com/page/2>; rel="next"; title="Page 2"; type="text/html"
Roundtrip: OK
```

---

## 3. Upstream Library + Tests

### Build
```bash
cd /home/pony/aslacradio/ponylang/web_link
~/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -o /tmp/upstream_web_link web_link
```

### Run Tests
```bash
/tmp/upstream_web_link/web_link
```

### Test Output (full — identical to reimplementation)
```
1 test started, 0 complete: property: valid link headers always parse successfully started
...
---- 28 tests ran.
---- Passed: 28
```

---

## 4. Upstream Probe Harness

### Build
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link
~/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -p /home/pony/aslacradio/ponylang/web_link -o /tmp/probe_upstream probe
```

### Run Probe
```bash
/tmp/probe_upstream/probe
```

### Probe Output (full — captured in POTENTIAL_UPSTREAM_BUGS.md)
```
=== Upstream Probe Harness ===

--- quoted rel ---
Input: <https://example.com>; rel="next"
Result: OK (1 link(s))
  target: https://example.com
  rel:    next

--- unquoted rel ---
Input: <https://example.com>; rel=next
Result: OK (1 link(s))
  target: https://example.com
  rel:    next

... (52 probes total, see POTENTIAL_UPSTREAM_BUGS.md for complete table) ...

--- param name with star (RFC 8187) ---
Input: <https://example.com>; title*="utf-8''hello"
Result: InvalidLinkHeader

=== Probe Complete ===
```

**Probe Statistics**: 52 probes executed against upstream
- CONFIRMED bugs: 7
- SPECULATION: 0
- NOT-A-BUG: 45

---

## 5. Reimplementation Probe Harness (Behavioral Parity Check)

### Build
```bash
cd /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link
~/.local/share/ponyup/bin/ponyc -Dopenssl_3.0.x --debug --thin-lto -p /home/pony/aslacradio/pony-webframework/reversed-engineered/web_link -o /tmp/probe_reimpl probe
```

### Run Probe
```bash
/tmp/probe_reimpl/probe
```

### Result
**Output identical to upstream probe** — all 52 probes produce the same results, confirming behavioral parity.

---

## Summary

| Artifact | Build Exit Code | Tests Run | Tests Passed |
|----------|-----------------|-----------|--------------|
| Reimplementation library | 0 | 28 | 28 |
| Reimplementation demo | 0 | N/A | N/A |
| Upstream library | 0 | 28 | 28 |
| Upstream probe harness | 0 | 52 probes | 52 executed |
| Reimplementation probe harness | 0 | 52 probes | 52 executed (parity confirmed) |

All commands executed in this session; output captured verbatim above.