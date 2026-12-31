#!/usr/bin/env bash
# Runs inside the pinned postgres:18.7 container (see restore-check.sh). Root only for apt and
# the venv; every check runs as the non-root postgres user with umask 022.
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null && apt-get install -y -qq --no-install-recommends python3 python3-venv python3-pip make git >/dev/null || exit 10
pg_config --version | grep -Eq '^PostgreSQL 18\.7([[:space:]]|$)' || { echo "not PostgreSQL 18.7"; exit 11; }
cp -a /src /work && chown -R postgres:postgres /work
python3 -m venv /venv && /venv/bin/python -m pip install -q --require-hashes -r /work/tests/contracts/requirements.lock \
  -r /work/services/students/requirements.lock -r /work/services/attendance/requirements.lock || exit 12
cat > /run.sh <<'IN'
set -uo pipefail
umask 022; export HOME=/tmp/h; mkdir -p $HOME; export PATH=/venv/bin:$PATH
cd /work; git config --global --add safe.directory '*'
echo "uid=$(id -u) umask=$(umask) $(postgres --version) $(python3 --version) HEAD=$(git rev-parse HEAD)"
python3 -c 'import psycopg, cv2; print("psycopg", psycopg.__version__, "cv2", cv2.__version__)'
rc=0
t() { local n=$1; shift; local s=$(date +%s); "$@" > /tmp/$n.log 2>&1; local e=$?; echo "GATE $n exit=$e secs=$(( $(date +%s)-s ))"; tail -n 6 /tmp/$n.log | sed 's/^/    /'; [ $e = 0 ] || rc=1; }
t restore-check make postgresql-restore-check
t restore-focused env CIRRUS_POSTGRES_TESTS=1 python3 -B -m unittest tests.test_postgresql_restore -v
grep -E '^(test_|FAIL|ERROR)' /tmp/restore-focused.log | sed 's/^/    /'
for p in control-drop-fk drop-finalization-review-trigger disable-audit-immutability neuter-reject-change-fn reset-audit-identity; do
  python3 -B /tools/probe.py $p > /tmp/p.log 2>&1; grep RESULT /tmp/p.log || echo "$p $(tail -1 /tmp/p.log)"; done
bash /tools/mutants.sh /work
t test-postgresql make test-postgresql
grep -E '^(FAIL|ERROR):' /tmp/test-postgresql.log | sed 's/^/    /'
exit $rc
IN
runuser -u postgres -- bash /run.sh
