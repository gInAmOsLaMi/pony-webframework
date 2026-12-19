#!/usr/bin/env python3
"""Classify changed paths into the package suites that must run.

Reads changed paths on stdin (one per line) or from `--diff <git-ref>`
(git diff --name-only <git-ref>). Writes `suite <package>=true|false`
for every package. A package runs when it changed OR when a package it
depends on changed. Build-infrastructure changes (.ci-scripts/,
.github/) run EVERY suite. Workshop/documentation paths (prose that
cannot affect builds) run NONE. Unknown paths run EVERYTHING — cannot
prove what they affect; skipping risks a false green. An EMPTY listing
also runs everything (the producer failed, not "nothing changed").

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


def internal_docs(path):
    """Workshop/documentation/sibling-tool paths that cannot affect
    package builds. Changes confined to these run NO suites: prose is
    prose, and sibling tools (github-watch) carry their own separate
    verification — the framework CI never spoke for them."""
    parts = path.split('/')
    if parts[0] in ('fleet', 'docs', '.opencode', 'github-watch'):
        return True
    if path in ('SUBAGENTS.md', 'CLAUDE.md', 'AGENTS.md', 'README.md'):
        return True
    return False


def build_infra(path):
    """Paths that can affect EVERY package build/test outcome."""
    parts = path.split('/')
    return parts[0] in ('.ci-scripts', '.github')


def classify(paths):
    """paths (list of str) -> set of packages that must run."""
    if not paths:
        return set(PACKAGES)
    needed = set()
    saw_real = False
    saw_any = False
    for path in paths:
        path = path.strip()
        if not path:
            continue
        saw_any = True
        parts = path.split('/')
        if parts[0] == 'packages' and len(parts) > 1 and parts[1] in PACKAGES:
            needed |= dependents(parts[1])
            saw_real = True
        elif internal_docs(path):
            continue
        elif build_infra(path):
            return set(PACKAGES)
        else:
            # unknown path: cannot prove which suites are unaffected
            # -> run everything (false-green rule)
            return set(PACKAGES)
    if not saw_any:
        # blank-only listing = producer failed, not "nothing changed"
        return set(PACKAGES)
    return needed if saw_real else set()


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
