#!/usr/bin/env bash
# PR #212 re-review (HA off): postgres.yaml runs the writer-change guard too.
#  1. The HA-off render is byte-identical to dev, for the fixture and the release example values.
#  2. End to end on the whole chart with HA off: lookup is replaced by a fixed live Service (helm
#     template has no cluster), and the render is refused or accepted as the helper says.
#  3. The render tests and k8s_render.py --ha, with the Docker-backed tests turned on.
set -uo pipefail
umask 022
cd "$REVIEW_SRC"
git fetch -q --no-tags https://github.com/nine11-tech/CIRRUS.git dev:refs/heads/review-dev || exit 1
DEV="$RUNNER_TEMP/dev"
git worktree add -q --detach "$DEV" refs/heads/review-dev || exit 1
echo "dev $(git -C "$DEV" rev-parse HEAD)"

python3 -B - "$REVIEW_SRC" "$DEV" "$RUNNER_TEMP/probe" <<'EOF'; a=$?
import importlib.util, json, shutil, sys
from pathlib import Path
src, dev, probe = map(Path, sys.argv[1:])

def load(root, name):
    spec = importlib.util.spec_from_file_location(name, root / 'scripts/checks/k8s_render.py')
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module); return module

k8s, k8s_dev = load(src, 'k8s_head'), load(dev, 'k8s_dev')
failures = []
# The release example carries placeholders the schema refuses; a documentation address fills the one
# that blocks the render. Exit code and stdout are compared (stderr holds image-pull progress).
release_fill = {'gateway': {'floatingIp': '203.0.113.10'}}
for values, override in ((k8s.VALUES, None), ('infrastructure/kubernetes/values-release.example.yaml', release_fill)):
    head, base = k8s.helm(src, values, override), k8s_dev.helm(dev, values, override)
    same = head[0] == 0 and head[:2] == base[:2]
    print(f'HA-off render of {values}: exit {head[0]}/{base[0]}, {len(head[1])} bytes, identical to dev: {same}')
    if not same:
        failures.append(f'{values} differs from dev: {head[2][-800:]}')

call = k8s.WRITER_GUARD_CALL_X1
lookup = '(lookup "v1" "Service" $.Release.Namespace "cirrus-postgres")'
plain = k8s.helm(src)
P, S = 'cirrus-postgres', 'cirrus-postgres-standby'
cases = (  # (label, live member, confirmWriterChange, None if accepted else refusal text)
    ('the review case: live standby, HA off, no confirmation', S, '',
     f'selects {S} as the writer, but these values declare {P}.'),
    ('a routine HA-off upgrade: live cirrus-postgres', P, '', None),
    ('promoting back with HA off, even confirmed (fail closed)', S, f'{S} to {P}',
     f'selects {S} as the writer, but HA is off'),
    ('a confirmation left in with HA off, live cirrus-postgres', P, f'{S} to {P}', None),
)
for label, live, confirm, refusal in cases:
    shutil.rmtree(probe, ignore_errors=True)
    shutil.copytree(src, probe, ignore=shutil.ignore_patterns('.git', 'node_modules'), symlinks=True)
    template = probe / k8s.CHART / 'templates/postgres.yaml'
    text = template.read_text(encoding='utf-8')
    assert text.count(call) == 1 and call.count(lookup) == 1, label
    fixed = f'(dict "spec" (dict "selector" (dict "app.kubernetes.io/name" "{live}")))'
    template.write_text(text.replace(call, call.replace(lookup, fixed)), encoding='utf-8')
    status, out, err = k8s.helm(probe, override={'ha': {'postgres': {'confirmWriterChange': confirm}}})
    if refusal is None:
        ok = status == 0 and out == plain[1]
        print(f'{label}: exit {status}, accepted, output identical to the plain render: {ok}')
    else:
        ok = status != 0 and refusal in err
        print(f'{label}: exit {status}, refused for "{refusal}": {ok}')
    if not ok:
        failures.append(f'{label}: {err.strip()[-800:]}')
print('\n'.join(failures) if failures else 'PASS: HA-off render unchanged; HA-off guard refuses and accepts as expected')
sys.exit(1 if failures else 0)
EOF

python3 -B scripts/checks/k8s_render.py --ha 2>&1 | tail -3; b=${PIPESTATUS[0]}
CIRRUS_K8S_RENDER_DOCKER=1 python3 -B -m unittest tests.test_k8s_render_ha tests.test_k8s_render 2>&1 | tail -4; c=${PIPESTATUS[0]}
git worktree remove --force "$DEV"
echo "ha-off probe exit=$a k8s_render --ha exit=$b render tests exit=$c"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]
