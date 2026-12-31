#!/usr/bin/env bash
# PR #215 at f790aad: focused tests, the three modules that failed on Kali, the chart-hiding
# probe, then single-point mutants. Exit 0: all green and every mutant applied (survivors listed).
# Exit 1: focused or named-module tests failed. Exit 3: a mutant could not be applied.
set -uo pipefail
cd "$REVIEW_SRC"
umask 022
python3 -c 'import confluent_kafka, hcl2; print("deps: confluent_kafka", confluent_kafka.version()[0], "| hcl2 ok")'
python3 -B -m unittest -v tests.test_runtime_provenance_observations tests.test_runtime_provenance_report \
  tests.test_release_acceptance > /tmp/focused.log 2>&1
focused=$?
grep -E '^(Ran|OK|FAILED)' /tmp/focused.log
grep -E 'skipped' /tmp/focused.log | head -5
echo "EXIT focused=$focused"
python3 -B -m unittest -v tests.test_notifications_main tests.test_swift_adapter tests.test_attendance_upload \
  > /tmp/kali3.log 2>&1
kali3=$?
grep -E '^(Ran|OK|FAILED)' /tmp/kali3.log
echo "skipped in the three modules: $(grep -c "skipped" /tmp/kali3.log)"
grep -E "skipped" /tmp/kali3.log | head -10
echo "EXIT kali3=$kali3"
[ "$focused" -eq 0 ] && [ "$kali3" -eq 0 ] || { tail -40 /tmp/focused.log /tmp/kali3.log; exit 1; }
python3 -B "$REVIEW_TOOLS/pr215/probe215d.py" "$REVIEW_SRC"
echo "EXIT probe=$?"
python3 -I -B "$REVIEW_TOOLS/pr215/mutate215d.py" "$REVIEW_SRC" > /tmp/mutants.log 2>&1
mutants=$?
cat /tmp/mutants.log
echo "EXIT mutants=$mutants"
grep -q 'NOT APPLIED' /tmp/mutants.log && exit 3
grep -q '^baseline exit=0$' /tmp/mutants.log || exit 1
echo "SURVIVED: $(grep -c ': SURVIVED' /tmp/mutants.log)  KILLED: $(grep -c ': KILLED' /tmp/mutants.log)"
exit "$mutants"
