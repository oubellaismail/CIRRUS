#!/usr/bin/env bash
# PR #215 at 3ee1c32: focused tests, then single-point mutants of the two runtime-provenance modules.
# Exit 0: baseline green and every mutant applied (survivors are listed, not failures).
# Exit 1: focused tests failed. Exit 3: a mutant could not be applied.
set -uo pipefail
cd "$REVIEW_SRC"
umask 022
python3 -B -m unittest -v tests.test_runtime_provenance_observations tests.test_runtime_provenance_report \
  tests.test_release_acceptance > /tmp/focused.log 2>&1
focused=$?
grep -E '^(Ran|OK|FAILED)' /tmp/focused.log
echo "EXIT focused=$focused"
[ "$focused" -eq 0 ] || { tail -40 /tmp/focused.log; exit 1; }
python3 -I -B "$REVIEW_TOOLS/pr215/mutate215b.py" "$REVIEW_SRC" > /tmp/mutants.log 2>&1
mutants=$?
cat /tmp/mutants.log
echo "EXIT mutants=$mutants"
grep -q 'NOT APPLIED' /tmp/mutants.log && exit 3
grep -q '^baseline exit=0$' /tmp/mutants.log || exit 1
echo "SURVIVED: $(grep -c ': SURVIVED' /tmp/mutants.log)  KILLED: $(grep -c ': KILLED' /tmp/mutants.log)"
exit "$mutants"
