#!/usr/bin/env bash
# PR #220 (S04-05) restore rehearsal checks on the pinned PostgreSQL 18.7 image, as upstream's
# observability-postgresql job uses: make postgresql-restore-check, the focused restore tests
# (CIRRUS_POSTGRES_TESTS=1), tamper probes on the restored database, comparison-logic mutants
# and make test-postgresql. Exit 0 only if restore-check, the focused tests and test-postgresql
# all pass. Probe and mutant outcomes are reported in the log and do not set the exit code.
# Usage: -f checks=none -f extra=pr220/restore-check.sh
set -uo pipefail
image=postgres:18.7-trixie@sha256:eb63372c1e05c755f55fa30cbd07aecc443676fc6c0fa90b9002d01537841e1a
grep -qF "$image" infrastructure/versions.toml || { echo "pinned postgres image not found in versions.toml"; exit 3; }
docker run --rm -v "$REVIEW_SRC":/src:ro -v "$REVIEW_TOOLS/pr220":/tools:ro "$image" bash /tools/inner.sh
code=$?
echo "restore-check.sh exit $code"
exit "$code"
