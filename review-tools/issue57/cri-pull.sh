#!/usr/bin/env bash
# Issue #57 (Dec 31): a native CRI pull of the exact Y migrations digest on the pinned k3s
# (rancher/k3s v1.35.10-k3s1, the versions.toml pin) on a GitHub-hosted runner, for comparison with
# the probe where it stalls. Prints runtime versions, the image's layers, and each pull's result.
set -uo pipefail
K3S='rancher/k3s:v1.35.10-k3s1@sha256:8262ca99a558dca0c0437443421986480b2359f9118f2371359f88a41514522f'
MIGRATIONS='ghcr.io/nine11-tech/cirrus-migrations:git-4615b4d9f3f5@sha256:5d84db153c16c77f63be09d44170a7d33389c08c33473e7403dec7101db344d0'
KEDA='ghcr.io/kedacore/keda:2.21.1@sha256:d09d92c0a310e3057a3c54df387b99abf2bf31352218dbe1adcb00e807886488'
NAME="k3s57-$$"
cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "== runner"; uname -m; nproc; free -m | sed -n 2p; df -h / | tail -1
ip -o link show | awk '{print $2, $4, $5}'

echo "== registry view of the migrations digest (anonymous)"
python3 - "$MIGRATIONS" <<'EOF'
import json, sys, urllib.request
ref = sys.argv[1]; repo = ref.split('/', 1)[1].split(':')[0]; digest = ref.split('@')[1]
token = json.load(urllib.request.urlopen(f'https://ghcr.io/token?scope=repository:{repo}:pull'))['token']
def get(d, accept):
    r = urllib.request.Request(f'https://ghcr.io/v2/{repo}/manifests/{d}',
                               headers={'Authorization': f'Bearer {token}', 'Accept': accept})
    return json.load(urllib.request.urlopen(r))
index = get(digest, 'application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json')
print('index mediaType', index.get('mediaType'))
for m in index.get('manifests', []):
    p = m.get('platform', {})
    print(' ', p.get('os'), p.get('architecture'), m['digest'], m.get('size'))
    if p.get('architecture') == 'amd64' and p.get('os') == 'linux':
        man = get(m['digest'], m['mediaType'])
        sizes = [l['size'] for l in man['layers']]
        print(f'  amd64: {len(sizes)} layers, {sum(sizes)} bytes; largest {max(sizes)}; mediaTypes',
              sorted({l["mediaType"] for l in man["layers"]}))
EOF

echo "== start k3s"
docker run -d --privileged --name "$NAME" --tmpfs /run --tmpfs /var/run "$K3S" \
  server --disable=traefik --disable=metrics-server >/dev/null || exit 1
for i in $(seq 1 90); do
  docker exec "$NAME" kubectl get nodes 2>/dev/null | grep -q ' Ready ' && break; sleep 2
done
docker exec "$NAME" kubectl get nodes -o wide || exit 1
echo "== versions"
docker exec "$NAME" k3s --version
docker exec "$NAME" k3s ctr version 2>&1 | sed -n '1,12p'
docker exec "$NAME" crictl version

rc=0
for ref in "$MIGRATIONS" "$KEDA"; do
  echo "== crictl pull $ref"
  start=$(date +%s.%N)
  timeout 600 docker exec "$NAME" crictl pull "$ref"; code=$?
  end=$(date +%s.%N)
  printf 'exit=%s seconds=%.2f\n' "$code" "$(echo "$end - $start" | bc)"
  [ "$code" = 0 ] || rc=1
done
echo "== images (digests)"
docker exec "$NAME" crictl images --digests | grep -E 'IMAGE|cirrus-migrations|keda'
docker exec "$NAME" crictl inspecti "$MIGRATIONS" | python3 -c 'import json,sys; s=json.load(sys.stdin)["status"]; print("repoDigests", s["repoDigests"], "size", s["size"])'
exit $rc
