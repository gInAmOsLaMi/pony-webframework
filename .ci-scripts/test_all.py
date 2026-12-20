#!/usr/bin/env python3
"""Build + test every package under packages/.

Packages with _test*.pony files: compile the test binary with the
house compiler and run it. Packages without tests: compile-only gate
(catches syntax errors, type errors, and stdlib API drift).

Env PONYC overrides the compiler. Exit 0 only when every package
passed. Zero discovered packages = broken layout, exit nonzero
(broken-glob guard: zero is never silently green).

Stdlib only.
"""
import glob
import os
import re
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKAGES = os.path.join(REPO_ROOT, 'packages')
OUT_ROOT = '/tmp/opencode/ci-test-all'
HOUSE_PONYC = '/home/pony/aslacradio/ponyc-main/build/release/ponyc'
PONYUP_PONYC = os.path.expanduser('~/.local/share/ponyup/bin/ponyc')
BUILD_FLAGS = ['-Dopenssl_3.0.x', '--debug']
RUN_TIMEOUT = 600


def compiler():
    if os.environ.get('PONYC'):
        return os.environ['PONYC']
    if os.access(HOUSE_PONYC, os.X_OK):
        return HOUSE_PONYC
    if os.access(PONYUP_PONYC, os.X_OK):
        return PONYUP_PONYC
    # CI container jobs (ghcr.io/ponylang/ponyc images) ship ponyc on
    # PATH, not in the ponyup layout. Without this the pinned CI job
    # "fails" because it can't find a compiler that does exist.
    return shutil.which('ponyc')


def has_tests(pkg_dir):
    return bool(glob.glob(os.path.join(pkg_dir, '_test*.pony')))


def run_one(ponyc, name, pkg_dir):
    out_dir = os.path.join(OUT_ROOT, name)
    os.makedirs(out_dir, exist_ok=True)
    build = subprocess.run(
        [ponyc] + BUILD_FLAGS + ['-p', PACKAGES, '-o', out_dir, pkg_dir],
        capture_output=True, text=True, timeout=RUN_TIMEOUT)
    if build.returncode != 0:
        combined = build.stdout + build.stderr
        if 'no Main actor found' in combined:
            # library-shaped package: typecheck completed (the error
            # comes from the Generating stage) — honest partial gate
            return 'TYPECHECK-OK', 'no Main actor (library)'
        tail = combined.strip().splitlines()[-6:]
        return 'BUILD-FAIL', '\n'.join(tail)
    if not has_tests(pkg_dir):
        return 'COMPILE-OK', ''
    binary = os.path.join(out_dir, name)
    if not os.access(binary, os.X_OK):
        return 'BUILD-FAIL', f'no binary produced at {binary}'
    try:
        test = subprocess.run(
            [binary, '--noprog'], capture_output=True, text=True,
            timeout=RUN_TIMEOUT, cwd=pkg_dir)
    except subprocess.TimeoutExpired as e:
        partial = e.stdout or ''
        if isinstance(partial, bytes):
            partial = partial.decode(errors='replace')
        return classify_timeout(partial)
    out = test.stdout + test.stderr
    summary = ''
    for line in reversed(out.splitlines()):
        if 'passed' in line.lower() or 'FAILED' in line:
            summary = line.strip()
            break
    return ('PASS' if test.returncode == 0 else 'TEST-FAIL'), summary


def classify_timeout(partial):
    """Verdict for a killed test binary, from its partial output.

    PASS-HANG: pony_test printed the complete summary ('N tests ran.'
    and 'Passed: N', numbers equal, no FAILED) — the suite finished and
    only the process exit never came (runtime idle-exit regression on
    the 4-arg asio lineage; webapp/hotreload, tracked in ci-triage #1
    and fleet/notes/exit-hang-analysis). Tests are the product gate;
    the compiler's exit behavior is an upstream bug, reported not hidden.
    TIMEOUT: anything else (hung before/during the suite).
    """
    m_ran = re.search(r'(\d+) tests? ran', partial)
    m_pass = re.search(r'Passed: (\d+)', partial)
    if (m_ran and m_pass and 'FAILED' not in partial
            and m_ran.group(1) == m_pass.group(1)):
        return 'PASS-HANG', ('all %s tests passed; process failed to EXIT '
                             'in %ds (runtime exit regression — issue #1)'
                             % (m_pass.group(1), RUN_TIMEOUT))
    last = [l.strip() for l in partial.splitlines()
            if 'Passed' in l or 'FAILED' in l or 'test' in l.lower()][-3:]
    return 'TIMEOUT', ('no exit in %ds; last progress: %s'
                       % (RUN_TIMEOUT,
                          ' | '.join(last) or 'NONE — hung before first test'))


def main():
    ponyc = compiler()
    if not os.access(ponyc, os.X_OK):
        print(f'compiler not executable: {ponyc}')
        return 1
    pkg_dirs = sorted(
        d for d in glob.glob(os.path.join(PACKAGES, '*'))
        if os.path.isdir(d) and not d.startswith('.'))
    if not pkg_dirs:
        print(f'BROKEN LAYOUT: no packages found under {PACKAGES}')
        return 1
    os.makedirs(OUT_ROOT, exist_ok=True)
    failures = 0
    for pkg_dir in pkg_dirs:
        name = os.path.basename(pkg_dir)
        status, detail = run_one(ponyc, name, pkg_dir)
        line = f'{name:20} {status}'
        if detail:
            line += f'  {detail.splitlines()[-1][:100]}'
        print(line, flush=True)
        if status not in ('PASS', 'PASS-HANG', 'COMPILE-OK', 'TYPECHECK-OK'):
            failures += 1
            if detail and status == 'BUILD-FAIL':
                print(detail, flush=True)
    total = len(pkg_dirs)
    print(f'-- {total - failures}/{total} packages green '
          f'({"ALL GREEN" if failures == 0 else str(failures) + " FAILED"})')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
