#!/bin/bash
# PR #218 at ba04858: the S04-18 runbook tests alone, verbose. Exit 0 only if they pass.
set -u
umask 022
cd "$REVIEW_SRC"
echo "HEAD $(git rev-parse HEAD) uid $(id -u) umask $(umask) $(python3 --version)"
python3 -B -m unittest discover -s tests -v -p test_s04_18_runbook.py
