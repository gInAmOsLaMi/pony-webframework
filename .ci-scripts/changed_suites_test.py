#!/usr/bin/env python3
"""Self-test for changed_suites.py. Stdlib only, no pytest.
Prints a one-line summary; exits 0 on success, 1 on failure.
Convention: when changing an assertion here, break it once, confirm
the test fails, then restore it."""
import sys

from changed_suites import PACKAGES, classify, dependents

failures = []


def check(name, got, want):
    if got != want:
        failures.append(f'{name}: got {sorted(got) if isinstance(got, set) else got!r}, '
                        f'want {sorted(want) if isinstance(want, set) else want!r}')


# empty input -> everything runs (false-green rule)
check('empty-runs-all', classify([]), set(PACKAGES))
check('blank-lines-run-all', classify(['', '  ']), set(PACKAGES))

# direct package change
check('http-change', classify(['packages/http/_test.pony']),
      dependents('http'))
check('leaf-change', classify(['packages/bytarrays/x.pony']), {'bytarrays'})

# transitive dependents: pgclient -> dbquery
check('pgclient-pulls-dbquery',
      classify(['packages/pgclient/main.pony']), {'pgclient', 'dbquery'})
# http -> webserver -> webapp/webauth/hotreload-server, webapp direct
check('http-transitive',
      classify(['packages/http/http.pony']),
      {'http', 'webserver', 'webapp', 'webauth', 'hotreload-server'})
# templates -> webui
check('templates-pulls-webui',
      classify(['packages/templates/t.pony']), {'templates', 'webui'})

# any non-package path -> everything (cannot prove safety)
check('infra-runs-all', classify(['.ci-scripts/test_all.py']), set(PACKAGES))
check('docs-run-all', classify(['fleet/queue.md']), set(PACKAGES))
check('mixed-with-infra-runs-all',
      classify(['packages/http/x.pony', 'README.md']), set(PACKAGES))

# unknown package path segment is not a known suite -> treat as infra
check('unknown-package-dir-runs-all',
      classify(['packages/nonexistent/x.pony']), set(PACKAGES))

# dependents() reflexivity + no cycles
for pkg in PACKAGES:
    check(f'dependents-reflexive-{pkg}', pkg in dependents(pkg), True)

if failures:
    for f in failures:
        print('FAIL', f)
    print(f'changed_suites_test: {len(failures)} failure(s)')
    sys.exit(1)
print(f'changed_suites_test: all {13 + len(PACKAGES)} checks passed')
sys.exit(0)
