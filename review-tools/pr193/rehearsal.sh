#!/usr/bin/env bash
# PR #193 after merging dev: the release rehearsal on the shared registry:2.8.3 pin,
# plus the S04-01 focused tests.
set -uo pipefail
umask 022
echo "registry pin: $(grep -A2 '^\[images.registry\]' infrastructure/versions.toml | grep '^target')"
test "$(grep -c '^\[images.registry\]' infrastructure/versions.toml)" = 1 || { echo "FAIL: images.registry declared more than once"; exit 1; }
make release-rehearsal; rc=$?
echo "release-rehearsal exit=$rc"
python3 -B -m unittest -v tests.test_release_registry 2>&1 | tail -5; t=${PIPESTATUS[0]}
for f in tests/test_release*.py; do echo "focused: $f"; done
python3 -B -m unittest discover -s tests -p 'test_release*.py' 2>&1 | tail -3; f=${PIPESTATUS[0]}
echo "focused exit=$f registry-test exit=$t"
[ $rc = 0 ] && [ $f = 0 ] && [ $t = 0 ]
