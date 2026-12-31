#!/usr/bin/env bash
# PR #217 (#61): the PR's own publish_service_images.py --verify, anonymous, against the seven
# images published from X 4615b4d9f3f5ed326e1953814b56e1bfdbd98e04 (tag git-4615b4d9f3f5).
# Reads tokens and index manifests from public GHCR only; no login, no layers, no push.
# Input: a throwaway versions.toml holding only these seven pins (the same references as
# candidate Y's infrastructure/versions.toml). Exit code = --verify's own.
set -u
cd "$REVIEW_SRC"
echo "PR head: $(git rev-parse HEAD)"
echo "UTC start: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
root=$(mktemp -d)
empty=$(mktemp -d)
mkdir -p "$root/infrastructure"
pin() { printf '[images.cirrus-%s]\ntarget = "ghcr.io/nine11-tech/cirrus-%s:git-4615b4d9f3f5@sha256:%s"\nstatus = "candidate"\n\n' "$1" "$1" "$2"; }
{
  pin auth          95c7dda27b30868efd323600abb794f451ef434c297e31138ebfbe7927618f5e
  pin students      38e4ad5fb556a093fba0143961f82d08fe45b970343b71783f71ac4b1d9e1d38
  pin attendance    41e88b19294c6e13e0395c0007e0b77e388809bd1e8a8068492463d5de2c0bb0
  pin notifications 02284bb51668ade3955eb76f0d03892af9f4b48c3c314431b5f541f636e75146
  pin recognition   ea8d8f85fe72245c5b32546bb3c03d2cade262901068daf47281727b88beb8b1
  pin migrations    5d84db153c16c77f63be09d44170a7d33389c08c33473e7403dec7101db344d0
  pin teacher-web   6a78d0c3702022e4ae65416ac1c41fed6771807f1ff240bbd95c521ea265186a
} > "$root/infrastructure/versions.toml"
echo "--- input versions.toml"
cat "$root/infrastructure/versions.toml"
echo "--- python3 -B scripts/build/publish_service_images.py --verify --root <tmp> --also migrations --also teacher-web"
echo "(no CIRRUS_REGISTRY_USER/PASSWORD, DOCKER_CONFIG empty)"
env -u CIRRUS_REGISTRY_USER -u CIRRUS_REGISTRY_PASSWORD DOCKER_CONFIG="$empty" \
  python3 -B scripts/build/publish_service_images.py --verify --root "$root" --also migrations --also teacher-web
code=$?
echo "UTC end: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "verify exit=$code"
exit "$code"
