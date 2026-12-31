import pathlib, shutil, subprocess, sys
# Mutants of scripts/architecture/deployment_diagram.py for PR #218. Exits 0 only if every mutant is killed.
src = pathlib.Path(sys.argv[1])
F = 'scripts/architecture/deployment_diagram.py'
M = [
 ('placement check off', "        if parent != expected_parent:\n", "        if False:\n"),
 ('flow endpoint check off', "        if (flow['source'], flow['target']) != (source, target):\n", "        if False:\n"),
 ('self-loop check off', "        if flow['source'] == flow['target']:\n", "        if False:\n"),
 ('duplicate id check off', "        if key in indexed:\n", "        if False:\n"),
 ('isprintable dropped', "and value == value.strip() and value.isprintable())", "and value == value.strip())"),
 ('kafka route compare off', "        if (producer, group, dlq) != (expected_producer, expected_group, expected_dlq):\n", "        if False:\n"),
 ('missing kafka routes off', "    if missing:\n        raise ValueError(f'missing mandatory Kafka routes", "    if False:\n        raise ValueError(f'missing mandatory Kafka routes"),
 ('unknown parent check off', "        if parent is not None and (not isinstance(parent, str) or parent not in components):\n", "        if False:\n"),
 ('flow section check off', "        if not isinstance(flow['section'], str) or flow['section'] not in SECTIONS:\n", "        if False:\n"),
 ('kafka sort dropped', "    return sorted(routes, key=lambda route: route['name'])", "    return routes[::-1]"),
 ('source file existence dropped', "and (ROOT / path).resolve().is_relative_to(ROOT) and (ROOT / path).is_file())", "and (ROOT / path).resolve().is_relative_to(ROOT))"),
 ('wrong kafka producer map', "    'notification.requested': 'notifications',\n", "    'notification.requested': 'attendance',\n"),
]
killed = 0
for name, old, new in M:
    work = pathlib.Path('/tmp/mut'); shutil.rmtree(work, ignore_errors=True); shutil.copytree(src, work, symlinks=True)
    p = work / F; t = p.read_text()
    assert t.count(old) == 1, name
    p.write_text(t.replace(old, new))
    r = subprocess.run([sys.executable, '-B', '-m', 'unittest', 'tests.test_deployment_diagram'], cwd=work, capture_output=True, text=True, timeout=300)
    k = r.returncode != 0; killed += k
    print(f"{'KILLED ' if k else 'SURVIVED'} {name}", flush=True)
print(f"{killed}/{len(M)} killed")
sys.exit(0 if killed == len(M) else 1)
