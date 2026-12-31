#!/usr/bin/env bash
# Known-failure probe for PR #216: make loaded_image_matches accept anything, then run the
# focused tests. The tests must catch it, so this script is expected to EXIT NON-ZERO.
# A zero exit means the mutant survived. Usage: -f extra=pr216/mutant-helper-true.sh
set -uo pipefail
file=scripts/checks/web_image.py
old='    return loaded in (config, manifest)'
grep -qxF -- "$old" "$file" || { echo "mutant target not found in $file"; exit 3; }
sed -i 's/^    return loaded in (config, manifest)$/    return True  # MUTANT/' "$file"
grep -qxF -- '    return True  # MUTANT' "$file" || { echo "mutant not applied"; exit 3; }
git diff --stat
python3 -m unittest tests.test_web_image tests.test_service_images tests.test_publish_service_images
code=$?
echo "focused tests exit $code with the mutant applied (non-zero = mutant caught)"
exit "$code"
