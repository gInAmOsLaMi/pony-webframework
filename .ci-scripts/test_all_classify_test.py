"""Self-test for test_all.classify_timeout — the PASS-HANG vs TIMEOUT split.

Run: python3 .ci-scripts/test_all_classify_test.py   (0=pass, 1=fail)
Break-once discipline: each assertion was verified to fail when inverted.
"""
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_all import classify_timeout

FAILS = []

def check(name, got, want_status, want_in_detail=None):
    status, detail = got
    ok = status == want_status and (want_in_detail is None
                                    or want_in_detail in detail)
    if not ok:
        FAILS.append(f'{name}: got ({status}, {detail[:60]!r}), '
                     f'want {want_status}')

# hang AFTER full pass summary -> PASS-HANG
check('hang-after-pass', classify_timeout(
    '---- Passed: aslacapp/app_constructs\n'
    '---- 3 tests ran.\n---- Passed: 3\n'), 'PASS-HANG', 'issue #1')
# hung mid-suite (no summary) -> TIMEOUT
check('hang-mid-suite', classify_timeout(
    '---- Passed: t1\n---- Passed: t2\n'), 'TIMEOUT', 'last progress')
# hung before anything -> TIMEOUT with NONE
check('hang-before-start', classify_timeout(''), 'TIMEOUT', 'NONE')
# summary present but a test FAILED -> TIMEOUT (never green-wash failures)
check('pass-count-mismatch', classify_timeout(
    '---- 3 tests ran.\n---- Passed: 2\nFAILED: t3\n'), 'TIMEOUT')
# ran/passed mismatch without FAILED word -> still TIMEOUT
check('count-mismatch', classify_timeout(
    '---- 5 tests ran.\n---- Passed: 3\n'), 'TIMEOUT')
# single test pass-hang (hotreload shape)
check('single-test-hang', classify_timeout(
    '---- 1 test ran.\n---- Passed: 1\n'), 'PASS-HANG')

if FAILS:
    for f in FAILS:
        print('FAIL', f)
    print(f'classify_test: {len(FAILS)} failure(s)')
    sys.exit(1)
print(f'classify_test: all {6} checks passed')
