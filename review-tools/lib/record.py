"""Turn one check's log and exit code into result.json and a summary row.

    python3 record.py CHECK EXIT_CODE LOG_FILE OUT_DIR

Runs on the GitHub runner only. The exit code is the one the shell recorded from the
command itself; nothing here changes it. Counts are read from the log for the reader's
convenience and never decide pass or fail.
"""
import json
import re
import sys
from pathlib import Path

RAN = re.compile(r'^Ran (\d+) tests? in ', re.M)
UNITTEST_END = re.compile(r'^(OK|FAILED)(?: \((.*)\))?\s*$', re.M)
CIRRUS_TESTS = re.compile(r'CIRRUS-TESTS run=(\d+) skipped=(\d+) executed=(-?\d+)')
GATE_LINE = re.compile(r'^(PASS|FAIL): (locks|lint|secrets|tests)\s*$', re.M)


def unittest_counts(text):
    """The last unittest result block in the log: ran, outcome and its details."""
    ran = RAN.findall(text)
    ends = UNITTEST_END.findall(text)
    if not ran or not ends:
        return {}
    outcome, details = ends[-1]
    counts = {'ran': int(ran[-1]), 'outcome': outcome}
    for part in filter(None, (p.strip() for p in (details or '').split(','))):
        key, _, value = part.partition('=')
        if value.isdigit():
            counts[key] = int(value)
    return counts


def main(argv):
    check, code, log, out = argv[1], int(argv[2]), Path(argv[3]), Path(argv[4])
    text = log.read_text(errors='replace') if log.exists() else ''
    result = {'check': check, 'exit': code}
    counts = unittest_counts(text)
    if counts:
        result['unittest'] = counts
    gate = CIRRUS_TESTS.search(text)
    if gate:
        result['gate_tests'] = dict(zip(('run', 'skipped', 'executed'), map(int, gate.groups())))
    lines = GATE_LINE.findall(text)
    if lines:
        result['gate'] = {name: verdict for verdict, name in lines}
    out.mkdir(parents=True, exist_ok=True)
    (out / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))


if __name__ == '__main__':
    main(sys.argv)
