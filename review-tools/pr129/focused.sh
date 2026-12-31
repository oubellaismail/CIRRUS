#!/usr/bin/env bash
# PR #129 after merging dev: the S04-03 failure-injection tests and the files the merge touched.
set -uo pipefail
umask 022
rc=0
for p in 'test_failure_injection*.py' 'test_recognition_worker*.py' 'test_notification*.py' 'test_observability*.py' 'test_kafka_tls*.py'; do
  python3 -B -m unittest discover -s tests -p "$p" 2>&1 | tail -3; r=${PIPESTATUS[0]}
  echo "$p exit=$r"; [ $r = 0 ] || rc=1
done
make -n failure-injection-check gateway-tls-check >/dev/null || rc=1
exit $rc
