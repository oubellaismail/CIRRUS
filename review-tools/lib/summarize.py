"""Collect every check's result.json into one table; exit 1 unless all expected checks exit 0.

    python3 summarize.py RESULTS_DIR EXPECTED_JSON PR SHA OUT_DIR

A check with no result.json (its job died before recording) counts as a failure.
"""
import json
import sys
from pathlib import Path


def counts(result):
    unit = result.get('unittest') or {}
    if unit:
        text = f"ran {unit['ran']}, {unit['outcome']}"
        extras = [f'{k} {v}' for k, v in unit.items() if k not in ('ran', 'outcome')]
        return text + (f" ({', '.join(extras)})" if extras else '')
    gate = result.get('gate')
    if gate:
        tests = result.get('gate_tests')
        text = ', '.join(f'{k} {v}' for k, v in gate.items())
        if tests:
            text += f"; tests run {tests['run']}, skipped {tests['skipped']}"
        return text
    return ''


def main(argv):
    results_dir, expected = Path(argv[1]), json.loads(argv[2])
    pr, sha, out = argv[3], argv[4], Path(argv[5])
    found = {}
    for path in sorted(results_dir.rglob('result.json')):
        data = json.loads(path.read_text())
        found[data['check']] = data
    rows, failed = [], []
    for check in expected:
        data = found.get(check)
        if data is None:
            rows.append((check, 'missing', 'job did not record a result'))
            failed.append(check)
            continue
        rows.append((check, str(data['exit']), counts(data)))
        if data['exit'] != 0:
            failed.append(check)
    lines = [f'## review-check: PR #{pr} at `{sha}`', '',
             '| Check | Exit | Counts |', '| --- | --- | --- |']
    lines += [f'| {c} | {e} | {n} |' for c, e, n in rows]
    lines += ['', f"**Overall: {'FAIL (' + ', '.join(failed) + ')' if failed else 'PASS'}**", '']
    out.mkdir(parents=True, exist_ok=True)
    (out / 'summary.md').write_text('\n'.join(lines))
    (out / 'summary.json').write_text(json.dumps(
        {'pr': int(pr), 'sha': sha, 'overall': 'FAIL' if failed else 'PASS', 'failed': failed,
         'checks': {c: found.get(c) for c in expected}}, indent=2) + '\n')
    print('\n'.join(lines))
    return 1 if failed else 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv))
