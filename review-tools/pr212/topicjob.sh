#!/usr/bin/env bash
# PR #212 (@ChAoUiv04sh's re-review): measure the HA topic Job (cirrus-kafka-topics) as the chart runs
# it, on the pinned k3s on a GitHub-hosted runner. `helm upgrade --install` of the chart with
# values-fixture.yaml + values-ha.yaml (three TLS brokers, RF 3, minISR 2), PostgreSQL and its Jobs
# switched off for this measurement only, kafkaTopics on. The Kafka CA and keystore come from the
# repo's own scripts/tls/kafka-cert.sh with CIRRUS_KAFKA_BROKERS=3, as the README's HA objects list.
# Run 1 is a fresh install (topics created), run 2 an upgrade on existing topics (reconcile path).
# Throwaway CA and keys live in $RUNNER_TEMP only and are deleted with the cluster.
set -uo pipefail
umask 077
cd "$REVIEW_SRC" || exit 1
K3S=$(sed -n '/^\[images.k3s\]/,/^\[/{s/^target = "\(.*\)"/\1/p}' infrastructure/versions.toml)
HELM=$(sed -n '/^\[images.helm\]/,/^\[/{s/^target = "\(.*\)"/\1/p}' infrastructure/versions.toml)
echo "k3s $K3S"; echo "helm $HELM"
NAME="k3s212-$$"; W="$RUNNER_TEMP/topicjob"; rm -rf "$W"; mkdir -p "$W/ca" "$W/out"
trap 'docker rm -f "$NAME" >/dev/null 2>&1; rm -rf "$W"' EXIT

echo "== runner"; lscpu | grep -E 'Model name|^CPU\(s\)'; free -m | sed -n 2p

CIRRUS_KAFKA_BROKERS=3 sh scripts/tls/kafka-cert.sh ca "$W/ca" cirrus >/dev/null || exit 1
CIRRUS_KAFKA_BROKERS=3 sh scripts/tls/kafka-cert.sh issue "$W/ca" "$W/out" cirrus >/dev/null || exit 1
echo "kafka-cert.sh: CA and 3-broker keystore issued ($(CIRRUS_KAFKA_BROKERS=3 sh scripts/tls/kafka-cert.sh names cirrus | wc -l) names)"

docker run -d --privileged --name "$NAME" --tmpfs /run --tmpfs /var/run "$K3S" \
  server --disable=traefik --disable=metrics-server >/dev/null || exit 1
k() { docker exec -i "$NAME" kubectl "$@"; }
for i in $(seq 1 90); do k get nodes 2>/dev/null | grep -q ' Ready ' && break; sleep 2; done
NODE=$(k get nodes -o name | head -1); k label "$NODE" cirrus.nine11.tech/pool=general >/dev/null
k get nodes -o wide
for i in $(seq 1 60); do k -n kube-system get pods 2>/dev/null | grep -q 'local-path.*Running' && break; sleep 2; done
k create namespace cirrus >/dev/null
docker cp "$W/out/keystore.pem" "$NAME:/tmp/keystore.pem"; docker cp "$W/out/ca.pem" "$NAME:/tmp/ca.pem"
k -n cirrus create secret generic cirrus-kafka-tls --from-file=keystore.pem=/tmp/keystore.pem >/dev/null
k -n cirrus create configmap cirrus-kafka-ca --from-file=ca.pem=/tmp/ca.pem >/dev/null
docker exec "$NAME" rm -f /tmp/keystore.pem /tmp/ca.pem
IP=$(docker inspect -f '{{.NetworkSettings.IPAddress}}' "$NAME")
docker exec "$NAME" cat /etc/rancher/k3s/k3s.yaml | sed "s#https://127.0.0.1:6443#https://$IP:6443#" > "$W/kubeconfig"
chmod 0644 "$W/kubeconfig"

cat > "$W/measure.yaml" <<'EOF'
# Measurement only: no PostgreSQL, so only the Kafka brokers and the topic Job run.
postgres: {enabled: false}
migrations: {enabled: false}
databaseRoles: {enabled: false}
EOF
chmod 0644 "$W/measure.yaml"
helm() {
  docker run --rm -v "$PWD:/src:ro" -v "$W:/w:ro" -w /src -e KUBECONFIG=/w/kubeconfig \
    -e HELM_CACHE_HOME=/tmp/c -e HELM_CONFIG_HOME=/tmp/c -e HELM_DATA_HOME=/tmp/c "$HELM" "$@"
}
F=infrastructure/kubernetes/fixtures
VALUES=(-f $F/values-fixture.yaml -f $F/values-ha.yaml -f /w/measure.yaml)
if ! helm template cirrus infrastructure/kubernetes/charts/cirrus -n cirrus "${VALUES[@]}" >/dev/null 2>"$W/err"; then
  echo "PostgreSQL off does not render: $(tail -3 "$W/err")"
  echo "Falling back: PostgreSQL on, migrations and roles off (later PostgreSQL hooks may fail; the topic Job is weight 0, first)"
  printf 'migrations: {enabled: false}\ndatabaseRoles: {enabled: false}\n' > "$W/measure.yaml"
fi
echo "== measurement overrides"; cat "$W/measure.yaml"

report() {
  echo "== $1: Job"
  k -n cirrus get job cirrus-kafka-topics -o json | python3 -c '
import json, sys, datetime as d
j = json.load(sys.stdin); s = j["status"]
p = lambda t: d.datetime.fromisoformat(t.replace("Z", "+00:00"))
created, start, done = j["metadata"]["creationTimestamp"], s.get("startTime"), s.get("completionTime")
print("created", created, "start", start, "complete", done, "succeeded", s.get("succeeded", 0), "failed", s.get("failed", 0))
if done:
    wall = (p(done) - p(created)).total_seconds()
    print(f"wall create->complete {wall:.0f} s; margin vs activeDeadlineSeconds 900: {900 - wall:.0f} s")'
  echo "== $1: pods"
  k -n cirrus get pods -l job-name=cirrus-kafka-topics -o json | python3 -c '
import json, sys
for p in json.load(sys.stdin)["items"]:
    c = (p["status"].get("containerStatuses") or [{}])[0].get("state", {})
    t = c.get("terminated", {})
    print(p["metadata"]["name"], p["status"].get("phase"), "started", t.get("startedAt"), "finished", t.get("finishedAt"), "exit", t.get("exitCode"))'
  for pod in $(k -n cirrus get pods -l job-name=cirrus-kafka-topics -o name); do
    echo "== $1: log $pod (timestamped)"; k -n cirrus logs --timestamps "$pod" | grep -E 'topic |WARN|ERROR|Exception' | cut -c1-200 | head -60
  done
  echo "== $1: brokers"; k -n cirrus get pods -l app.kubernetes.io/name=cirrus-kafka -o wide
}

for run in 1 2; do
  label=$([ $run = 1 ] && echo "run 1 (fresh install, topics created)" || echo "run 2 (upgrade, topics exist: reconcile)")
  echo "== $label: helm upgrade --install"
  start=$(date +%s)
  helm upgrade --install cirrus infrastructure/kubernetes/charts/cirrus -n cirrus "${VALUES[@]}" --timeout 20m
  code=$?
  echo "helm exit=$code after $(( $(date +%s) - start )) s"
  report "$label"
  [ $code = 0 ] || { echo "helm failed on $label"; k -n cirrus get pods; k -n cirrus get events --sort-by=.lastTimestamp | tail -30; exit 1; }
done
