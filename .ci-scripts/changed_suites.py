#!/usr/bin/env python3
"""Classify changed paths into the package suites that must run.

Reads changed paths on stdin (one per line) or from `--diff <git-ref>`
(git diff --name-only <ref>). Writes `suite <package>=true|false` for
every package. A package runs when it changed OR when a package it
depends on changed. Any path outside packages/ (framework infra:
.ci-scripts, fleet rules that govern builds, workspace config) or an
EMPTY listing runs EVERY suite — empty means the producer failed, not
that nothing changed; skipping risks a false green.

Dependency graph extracted from `use` lines across packages/ on
2026-12-19; keep in sync when packages add cross-package uses
(verify: grep -h '^use ' packages/*/*.pony).

Stdlib only.
"""
import subprocess
import sys

PACKAGES = [
    'bytarrays', 'dbquery', 'hotreload', 'hotreload-server', 'http',
    'pgclient', 'templates', 'webapp', 'webauth', 'webserver',
    'websocket', 'webui',
]

# package -> packages it depends on (uses their code)
DEPS = {
    'dbquery': ['pgclient'],
    'hotreload-server': ['hotreload', 'http', 'webserver'],
    'webapp': ['http', 'webserver'],
    'webauth': ['webserver'],
    'webserver': ['http'],
    'webui': ['templates'],
}


def dependents(pkg):
    """Packages that must re-run when pkg changes (reverse graph,
    transitive)."""
    out = {pkg}
    frontier = [pkg]
    while frontier:
        cur = frontier.pop()
        for consumer, deps in DEPS.items():
            if cur in deps and consumer not in out:
                out.add(consumer)
                frontier.append(consumer)
    return out


def classify(paths):
    """paths (list of str) -> set of packages that must run."""
    if not paths:
        return set(PACKAGES)
    needed = set()
    for path in paths:
        path = path.strip()
        if not path:
            continue
        parts = path.split('/')
        if parts[0] == 'packages' and len(parts) > 1 and parts[1] in PACKAGES:
            needed |= dependents(parts[1])
        else:
            # infra/config/docs change: cannot prove which suites are
            # unaffected -> run everything (false-green rule)
            return set(PACKAGES)
    return needed or set(PACKAGES)


def main(argv):
    if len(argv) >= 3 and argv[1] == '--diff':
        diff = subprocess.run(
            ['git', 'diff', '--name-only', argv[2]],
            capture_output=True, text=True, check=True)
        paths = diff.stdout.splitlines()
    else:
        paths = sys.stdin.read().splitlines()
    needed = classify([p for p in paths if p.strip()])
    for pkg in PACKAGES:
        print(f'suite {pkg}={"true" if pkg in needed else "false"}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
