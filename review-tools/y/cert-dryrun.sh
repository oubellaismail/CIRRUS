#!/usr/bin/env bash
# Dry run of the certificate steps of docs/operations/checkpoint2-deploy.md at Y, with the
# documentation address 192.0.2.10 (RFC 5737) in place of the real floating IP. Everything is
# made in a throwaway folder outside git and deleted at the end; no key is printed.
#  1. gateway-cert.sh ca + issue (CIRRUS_CERT_DAYS=14), the fingerprint the witness gets by a
#     second channel, and openssl verify by IP.
#  2. kafka-cert.sh ca + issue (CIRRUS_CERT_DAYS=14), its names.
#  3. make gateway-tls-check and make kafka-cert-check at Y.
set -uo pipefail
umask 022
Y=ae45818cf5fcca7cc5d3bc69c3498864c1ecdc1c
IP=192.0.2.10
cd "$REVIEW_SRC"
git fetch -q --no-tags https://github.com/nine11-tech/CIRRUS.git "$Y" || exit 1
WT="$RUNNER_TEMP/y"; git worktree add -q --detach "$WT" "$Y" || exit 1
cd "$WT"; echo "checkout $(git rev-parse HEAD)"; openssl version
P=$(mktemp -d "$RUNNER_TEMP/private.XXXX"); chmod 700 "$P"
trap 'rm -rf "$P"; git -C "$REVIEW_SRC" worktree remove --force "$WT"' EXIT
rc=0; step() { echo "== $*"; }

step "gateway CA and certificate for IP:$IP"
mkdir -m 700 "$P/gw-ca" "$P/gw-out"
sh scripts/tls/gateway-cert.sh ca "$P/gw-ca" "IP:$IP" || rc=1
CIRRUS_CERT_DAYS=14 sh scripts/tls/gateway-cert.sh issue "$P/gw-ca" "$P/gw-out" "IP:$IP" || rc=1
ls -l "$P/gw-ca" "$P/gw-out" | awk '{print $1, $NF}'
openssl x509 -in "$P/gw-out/tls.crt" -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage
echo "CA fingerprint (send by a second channel):"
openssl x509 -in "$P/gw-ca/ca.pem" -noout -fingerprint -sha256
openssl verify -x509_strict -purpose sslserver -verify_ip "$IP" -CAfile "$P/gw-ca/ca.pem" "$P/gw-out/tls.crt" || rc=1
echo "a wrong IP must fail:"; openssl verify -purpose sslserver -verify_ip 192.0.2.11 -CAfile "$P/gw-ca/ca.pem" "$P/gw-out/tls.crt" && rc=1 || true
echo "DNS SAN must be refused:"; mkdir -m 700 "$P/gw-dns"; sh scripts/tls/gateway-cert.sh ca "$P/gw-dns" DNS:gateway.example && rc=1 || true

step "Kafka CA and broker keystore"
mkdir -m 700 "$P/kafka-ca" "$P/kafka-out"
sh scripts/tls/kafka-cert.sh ca "$P/kafka-ca" || rc=1
CIRRUS_CERT_DAYS=14 sh scripts/tls/kafka-cert.sh issue "$P/kafka-ca" "$P/kafka-out" || rc=1
ls -l "$P/kafka-ca" "$P/kafka-out" | awk '{print $1, $NF}'
sh scripts/tls/kafka-cert.sh names || true
openssl x509 -in "$P/kafka-out/ca.pem" -noout -fingerprint -sha256 -enddate

step "make gateway-tls-check"; make gateway-tls-check 2>&1 | tail -4; a=${PIPESTATUS[0]}
step "make kafka-cert-check"; make kafka-cert-check 2>&1 | tail -4; b=${PIPESTATUS[0]}
echo "certificate steps rc=$rc gateway-tls-check exit=$a kafka-cert-check exit=$b"
[ $rc = 0 ] && [ $a = 0 ] && [ $b = 0 ]
