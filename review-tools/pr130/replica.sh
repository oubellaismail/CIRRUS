#!/usr/bin/env bash
# PR #130 after merging dev: the S04-02 offline replica-recovery check and its tests.
set -uo pipefail
umask 022
make replica-recovery-check; a=$?
python3 -B -m unittest discover -s tests -p 'test_replica*.py' 2>&1 | tail -3; b=${PIPESTATUS[0]}
make -n burst-check >/dev/null; c=$?
echo "replica-recovery-check exit=$a tests exit=$b burst-check-target exit=$c"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]
