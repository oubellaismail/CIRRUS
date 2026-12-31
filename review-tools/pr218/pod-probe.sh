#!/bin/bash
# PR #218 at ba04858: can the runbook's pod probe (network point 8) run inside the pinned
# Attendance image of Y? Uses a throwaway IP-only CA on 127.0.0.1 and the runbook's exact
# openssl command, with the image's own user and a read-only root. Exit 0 only if the right CA
# prints "Verification: OK" and a wrong CA and a wrong IP are refused.
set -u
IMG=ghcr.io/nine11-tech/cirrus-attendance:git-4615b4d9f3f5@sha256:41e88b19294c6e13e0395c0007e0b77e388809bd1e8a8068492463d5de2c0bb0
D=$(mktemp -d); cd "$D"; chmod 755 "$D"
ca() { openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj "/CN=$1" \
  -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign -keyout "$1.key" -out "$1.pem" 2>/dev/null; }
ca gw; ca other
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj /CN=gateway -keyout leaf.key -out leaf.csr 2>/dev/null
printf 'subjectAltName=IP:127.0.0.1\nextendedKeyUsage=serverAuth\n' > ext.cnf
openssl x509 -req -in leaf.csr -CA gw.pem -CAkey gw.key -CAcreateserial -days 1 -extfile ext.cnf -out leaf.pem 2>/dev/null
chmod 644 ./*.pem
openssl s_server -accept 127.0.0.1:8443 -cert leaf.pem -key leaf.key -www -quiet >/dev/null 2>&1 &
srv=$!; sleep 1
docker pull -q "$IMG" >/dev/null || exit 3
run() { docker run --rm --network host --read-only --user 10001:10001 --cap-drop ALL -v "$D:/ca:ro" --entrypoint sh "$IMG" -c "$1"; }
echo "== tools in the image"; run 'command -v openssl && openssl version'; tools=$?
probe() { run "openssl s_client -connect 127.0.0.1:8443 -CAfile /ca/$1 -verify_return_error -verify_ip $2 </dev/null 2>&1 | grep -E 'Verification|verify error' ; exit 0"; }
echo "== right CA, right IP"; right=$(probe gw.pem 127.0.0.1); echo "$right"
echo "== wrong CA";          wca=$(probe other.pem 127.0.0.1); echo "$wca"
echo "== wrong IP";          wip=$(probe gw.pem 127.0.0.2); echo "$wip"
kill $srv
ok=0
[ $tools = 0 ] || ok=1
echo "$right" | grep -qx 'Verification: OK' || ok=1
echo "$wca" | grep -q 'Verification: OK' && ok=1
echo "$wip" | grep -q 'Verification: OK' && ok=1
echo "=== RESULT tools=$tools ok=$ok"
exit $ok
