#!/usr/bin/env bash
# Focused tests for the image-build checks (PR #216's area). Runs in the PR checkout.
# Usage: -f extra=examples/focused-tests.sh
set -uo pipefail
python3 -m unittest tests.test_web_image tests.test_service_images tests.test_publish_service_images
