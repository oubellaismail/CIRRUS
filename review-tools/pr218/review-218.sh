#!/bin/bash
# PR #218 re-review at 7923f83: focused Python tests, 12 mutants of the S04-17 diagram
# generator (all must be killed), and the apps/web suite with Node 24.21.0 (digest-pinned
# image) and npm 12.2.0 (sha512-checked). Exits 0 only if every step passes and the runner
# tests skip nothing.
set -u
umask 022
HERE="$REVIEW_TOOLS/pr218"
NODE_IMAGE=node:24.21.0-bookworm-slim@sha256:d6aa754f16b3197301076f047b5def2f02ea1dbbc2ca920407d46d7ec7f87b20
PW_IMAGE=mcr.microsoft.com/playwright:v1.65.1-noble@sha256:1507cbfc550a63a6b7396791ca4f00df17beb56342d2447b3f106c306f525579
NPM_SHA512=66c2632a94e796649738b2d7894d710c2cc2e1696893823066687f6b0d8a52e5f2b54eeaeaa32ffdc513ecca1e49ff794a5c2ec3f9515d879f1b3182b291cf35
SECCOMP_SHA256=cc3e61cabda6bbc1e53e54d27ba4d55a9d3be829b6dd1a596f4a7b31b1cc7849
T=${RUNNER_TEMP:-/tmp}/r218
mkdir -p "$T"
results=()
step() { local name=$1; shift; echo "=== $name: $*"; "$@"; local c=$?; echo "=== $name exit=$c"; results+=("$name=$c"); }

cd "$REVIEW_SRC"
echo "HEAD $(git rev-parse HEAD) uid $(id -u) umask $(umask) $(python3 --version)"
for p in test_deployment_diagram test_s04_18_runbook test_s04_19_preparation test_s04_12_presentation test_release_acceptance; do
  step "focused-$p" python3 -B -m unittest discover -s tests -p "$p.py"
done
step mutants python3 -B "$HERE/mutants.py" "$REVIEW_SRC"

# Node from the digest-pinned image, copied out as this user; then the checked npm.
setup_node() {
  set -e
  docker pull -q "$NODE_IMAGE" >/dev/null
  id=$(docker create "$NODE_IMAGE")
  docker cp "$id:/usr/local/." "$T/node"
  docker rm "$id" >/dev/null
  curl -fsSL https://registry.npmjs.org/npm/-/npm-12.2.0.tgz -o "$T/npm.tgz"
  printf '%s  %s\n' "$NPM_SHA512" "$T/npm.tgz" | sha512sum --check
  PATH="$T/node/bin:$PATH" npm install --global --ignore-scripts --no-audit --no-fund "$T/npm.tgz"
  PATH="$T/node/bin:$PATH"; test "$(node --version)" = v24.21.0; test "$(npm --version)" = 12.2.0
  echo "node $(node --version) npm $(npm --version)"
}
mkdir -p "$T/node"
step setup-node bash -c "$(declare -f setup_node); T=$T NODE_IMAGE=$NODE_IMAGE NPM_SHA512=$NPM_SHA512; setup_node"
export PATH="$T/node/bin:$PATH"
cd "$REVIEW_SRC/apps/web"
step npm-ci npm ci
step typecheck npm run typecheck
step test-unit npm run test:unit
# The runner tests need certutil and Chromium, or two of them skip. Ubuntu 24.04 blocks the
# unprivileged user namespaces that Chromium's sandbox needs; lift that on this throwaway runner
# so the tests run with the sandbox on, as the project requires.
step userns sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
step runner-deps bash -c 'sudo apt-get install -y -q libnss3-tools >/dev/null && npx playwright install chromium >/dev/null && command -v certutil'
node --test scripts/run-acceptance.test.mjs > "$T/runner.log" 2>&1; c=$?
cat "$T/runner.log"
skipped=$(sed -n -E "s/^(# skip|ℹ skipped) ([0-9]+)\$/\\2/p" "$T/runner.log")
echo "=== runner-tests exit=$c skipped=${skipped:-?}"
results+=("runner-tests=$c" "runner-skipped=${skipped:-unknown}")
[ "${skipped:-x}" = 0 ] || results+=("runner-skip-check=1")
# Browser tests in the pinned Playwright image, as in #155's web job.
printf '%s  %s\n' "$SECCOMP_SHA256" "$HERE/playwright-chromium.json" | sha256sum --check || results+=("seccomp=1")
step test-e2e docker run --rm --shm-size=1g --user "$(id -u):$(id -g)" \
  --cap-drop ALL --cap-add SYS_CHROOT --security-opt no-new-privileges \
  --security-opt "seccomp=$HERE/playwright-chromium.json" \
  --env CI=true --env HOME=/tmp/home \
  --env PATH=/opt/node/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  --volume "$T/node:/opt/node:ro" --volume "$REVIEW_SRC:/work" --workdir /work/apps/web \
  "$PW_IMAGE" sh -c 'node --version && npm --version && npm run test:e2e'

echo "=== RESULTS ${results[*]}"
for r in "${results[@]}"; do
  case "$r" in runner-skipped=*) ;; *=0) ;; *) exit 1 ;; esac
done
exit 0
