#!/usr/bin/env bash
# Issue #57 follow-up: the effective CRI image-pull settings (use_local_image_pull and the transfer
# path) of the pinned k3s on a GitHub-hosted runner, and the containerd debug log of one pull of the
# exact Y migrations digest: which hosts each blob came from and whether the transfer service ran it.
set -uo pipefail
K3S='rancher/k3s:v1.35.10-k3s1@sha256:8262ca99a558dca0c0437443421986480b2359f9118f2371359f88a41514522f'
MIGRATIONS='ghcr.io/nine11-tech/cirrus-migrations:git-4615b4d9f3f5@sha256:5d84db153c16c77f63be09d44170a7d33389c08c33473e7403dec7101db344d0'
NAME="k3s57c-$$"
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
docker run -d --privileged --name "$NAME" --tmpfs /run --tmpfs /var/run "$K3S" \
  server --debug --disable=traefik --disable=metrics-server >/dev/null 2>&1 || exit 1
for i in $(seq 1 90); do docker exec "$NAME" kubectl get nodes 2>/dev/null | grep -q ' Ready ' && break; sleep 2; done
x() { docker exec "$NAME" "$@"; }
CFG=/var/lib/rancher/k3s/agent/etc/containerd/config.toml
LOG=/var/lib/rancher/k3s/agent/containerd/containerd.log

echo "== k3s args and env"; x k3s --version | head -1
echo "== generated $CFG"; x cat "$CFG"
echo "== config.toml.tmpl / registries.yaml present?"
x sh -c 'ls -l /var/lib/rancher/k3s/agent/etc/containerd/ /etc/rancher/k3s/ 2>&1'
echo "== containerd config dump: image and transfer sections"
x sh -c "containerd --config $CFG config dump 2>/dev/null || k3s ctr version" \
  | awk '/^\[plugins\.("io\.containerd\.cri\.v1\.images"|"io\.containerd\.transfer\.v1\.local"|"io\.containerd\.cri\.v1\.runtime")\]/{p=1} /^\[/{if(!($0 ~ /cri\.v1\.images|transfer\.v1\.local/))p=0} p' | head -80
echo "== crictl info: image config"
x crictl info | python3 -c '
import json, sys
d = json.load(sys.stdin)
def walk(o, path=""):
    if isinstance(o, dict):
        for k, v in o.items(): walk(v, f"{path}.{k}" if path else k)
    elif any(s in path.lower() for s in ("localimagepull", "image_pull", "imagepull", "maxconcurrent", "snapshotter", "registry", "transfer", "discardunpacked", "pinnedimages", "progresstimeout", "pullprogress")):
        print(path, "=", json.dumps(o))
walk(d)'
echo "== crictl pull (debug log captured)"
before=$(x sh -c "wc -l < $LOG")
start=$(date +%s.%N); timeout 600 docker exec "$NAME" crictl pull "$MIGRATIONS"; code=$?
printf 'exit=%s seconds=%.2f\n' "$code" "$(echo "$(date +%s.%N) - $start" | bc)"
echo "== containerd log lines for this pull (pull path, hosts, blobs, transfer)"
x sh -c "tail -n +$((before + 1)) $LOG" \
  | grep -iE 'PullImage|transfer|local image pull|fetch|resolv|do request|redirect|pkg-containers|ghcr.io|blob|ingest|progress|unpack|error|warn' \
  | sed -E 's/(authorization|Authorization|token)[^ ]*/\1=<redacted>/g' | cut -c1-320 | head -120
echo "== distinct hosts seen in the pull log"
x sh -c "tail -n +$((before + 1)) $LOG" | grep -oE 'https?://[a-zA-Z0-9.-]+' | sort | uniq -c
exit $code
