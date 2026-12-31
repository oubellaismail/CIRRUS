"""Probe: tamper with the restored DB right after pg_restore; does rehearse() still PASS?"""
import subprocess, sys
from pathlib import Path
sys.path.insert(0, '.')
import scripts.checks.postgresql_restore as r
SQL = {
 'control-drop-fk': "ALTER TABLE students.enrollments DROP CONSTRAINT enrollments_student_id_fkey;",
 'drop-finalization-review-trigger': "DROP TRIGGER reviewed_finalization ON attendance.finalizations;",
 'disable-audit-immutability': "ALTER TABLE attendance.audit_log DISABLE TRIGGER immutable_audit;",
 'neuter-reject-change-fn': "CREATE OR REPLACE FUNCTION attendance.reject_change() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN RETURN NEW; END$$;",
 'reset-audit-identity': "ALTER TABLE attendance.audit_log ALTER COLUMN audit_id RESTART WITH 1;",
}[sys.argv[1]]
orig = r.command
def cmd(args, env):
    orig(args, env)
    if args[0].endswith('pg_restore'):
        subprocess.run([str(Path(args[0]).parent / 'psql'), '-X', '-qAt', '-v', 'ON_ERROR_STOP=1',
                        '-d', 'cirrus_restore_test', '-c', SQL], env=env, check=True, capture_output=True)
r.command = cmd
try:
    print(sys.argv[1], 'RESULT', r.rehearse()['status'])
except Exception as e:
    print(sys.argv[1], 'RESULT FAIL', type(e).__name__, str(e)[:200])
