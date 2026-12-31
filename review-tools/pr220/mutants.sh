#!/bin/bash
# Inside container. $1 = pristine repo copy. Real tests only when unit tests miss the mutant.
set -u
SRC=$1; F=scripts/checks/postgresql_restore.py
run() {
  rm -rf /tmp/m && cp -a "$SRC" /tmp/m && cd /tmp/m
  sed -i "$2" $F
  if git diff --quiet; then echo "MUTANT $1: NOT APPLIED"; cd /; return; fi
  python3 -B -m unittest tests.test_postgresql_restore >/tmp/m.log 2>&1; u=$?
  r=-
  if [ $u = 0 ] && [ "$3" = 1 ]; then CIRRUS_POSTGRES_TESTS=1 python3 -B -m unittest tests.test_postgresql_restore >/tmp/r.log 2>&1; r=$?; fi
  echo "MUTANT $1: unit_exit=$u real_exit=$r"; cd /
}
run M1-no-count-check 's/if len(rows.get(name, \[\])) != count:/if False:/' 1
run M2-no-migration-check "s/raise VerificationError('Migration history mismatch')/pass/" 1
run M3-rows-only 's/if before != after:/if before[0] != after[0]:/' 1
run M4-no-golden-csv "s/or csv_after.encode() != (ROOT/or False and (ROOT/" 1
run M5-no-before-after-csv 's/if csv_before != csv_after or/if/' 1
run M6-no-unvalidated-check "s/raise VerificationError('Unvalidated foreign key or check constraint')/pass/" 1
run M7-no-constraint-defs "s/CASE WHEN p.contype IN ('f','p','u','x') THEN pg_get_constraintdef(p.oid) ELSE '' END/''/" 1
run M8-no-integrity 's/^        check_integrity(cluster)$/        pass/' 1
run M9-no-version 's/if require_pinned and version.split()\[0\] != .18.7.:/if False:/' 1
run M10-no-repo-guard 's/if any(backup.resolve/if False and any(backup.resolve/' 1
run M11-stderr-inherit 's/stderr=subprocess.DEVNULL, timeout/stderr=None, timeout/' 1
run M12-skip-restore-compare 's/^        verify(before, after)$/        verify(before, before)/' 1
run M13-catalog-ignored 's/return rows, constraints, catalog/return rows, constraints, ""/' 1
run M14-no-tgenabled "s/||t.tgenabled::text||':'||/||/" 1
run M15-no-audit-probe "s/UPDATE attendance.audit_log SET reason='synthetic-tamper';/RAISE check_violation;/" 1
run M16-no-child-env-guard 's/if ({key for key in os.environ/if False and ({key for key in os.environ/' 1
run M17-no-function-defs "s/||':'||pg_get_functiondef(p.oid)//" 1
