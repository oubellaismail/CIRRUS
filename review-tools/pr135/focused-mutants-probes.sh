# PR #135 re-review at 93d84c1: focused tests, mutant probes and security probes.
# Exit code = the focused-test run's own exit code. Mutant lines report each mutated
# unittest run's own exit code: KILLED means it exited non-zero (expected), SURVIVED means 0.
# A mutant script exits 0 itself; the mutant verdicts are in the log, not in this exit code.
set -u
cd "$REVIEW_SRC"
echo "HEAD $(git rev-parse HEAD) uid=$(id -u) umask=$(umask)"
python3 -m unittest tests.test_least_privilege tests.test_swift_http_adapter \
  tests.test_recognition_scoped_access tests.test_recognition_worker \
  tests.test_recognition_consumer tests.test_attendance_upload tests.test_swift_security_probe
focused=$?
echo "focused exit=$focused"
echo "== mutants carried over from the 926da89 review"
python3 "$REVIEW_TOOLS/pr135/mutants_926da89.py"; echo "mutant script exit=$?"
echo "== mutants on the 93d84c1 changes"
python3 "$REVIEW_TOOLS/pr135/mutants_93d84c1.py"; echo "mutant script exit=$?"
echo "== probes"
python3 "$REVIEW_TOOLS/pr135/probes.py"; echo "probe script exit=$?"
git status --porcelain
exit "$focused"
