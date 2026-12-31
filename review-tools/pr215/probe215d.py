"""Probe for PR #215 at f790aad: does checkout_identity refuse chart changes hidden from `git status`?

Builds a fresh full repository holding the PR's chart, then applies one vector at a time.
Prints ACCEPT (the collector would treat the checkout as Y) or REFUSE <message>. Informational: exit 0.
"""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SRC = Path(sys.argv[1])
sys.path.insert(0, str(SRC))
from scripts.checks import runtime_provenance_report as report  # noqa: E402

CHART = "infrastructure/kubernetes/charts/cirrus"
TARGET = CHART + "/Chart.yaml"
ENV = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


def sh(repo, *args, check=True):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=probe", "-c", "user.email=probe@example.invalid",
                           *args], check=check, capture_output=True, text=True, env=ENV).stdout.strip()


def fresh():
    repo = Path(tempfile.mkdtemp(prefix="probe215d-"))
    sh(repo, "init", "-q")
    shutil.copytree(SRC / CHART, repo / CHART)
    (repo / "README").write_text("synthetic\n")
    sh(repo, "add", "-A")
    sh(repo, "commit", "-q", "-m", "synthetic Y")
    return repo, sh(repo, "rev-parse", "HEAD")


def edit(repo):
    with open(repo / TARGET, "a", encoding="utf-8") as stream:
        stream.write("# HIDDEN-CHANGE\n")


def v_clean(repo):
    pass


def v_untracked(repo):
    (repo / CHART / "templates/extra.yaml").write_text("kind: ConfigMap\n")


def v_ignored(repo):
    (repo / ".git/info/exclude").write_text("extra.yaml\n")
    (repo / CHART / "templates/extra.yaml").write_text("kind: ConfigMap\n")


def v_skip_worktree(repo):
    sh(repo, "update-index", "--skip-worktree", TARGET)
    edit(repo)


def v_assume_unchanged(repo):
    sh(repo, "update-index", "--assume-unchanged", TARGET)
    edit(repo)


def v_ignore_stat(repo):
    sh(repo, "config", "core.ignoreStat", "true")
    sh(repo, "update-index", "--really-refresh", check=False)
    edit(repo)


def v_clean_filter(repo):
    # A repository-local clean filter strips the added line, so status compares equal content.
    (repo / ".git/info/attributes").write_text("*.yaml filter=hide\n")
    sh(repo, "config", "filter.hide.clean", "grep -v HIDDEN-CHANGE")
    sh(repo, "config", "filter.hide.smudge", "cat")
    edit(repo)


def v_fsmonitor(repo):
    hook = repo / ".git/hooks/fake-fsmonitor"
    hook.write_text("#!/bin/sh\nexit 0\n")
    hook.chmod(0o755)
    sh(repo, "config", "core.fsmonitor", str(hook))
    sh(repo, "config", "core.fsmonitorHookVersion", "1")
    sh(repo, "update-index", "--fsmonitor", check=False)
    sh(repo, "status", "--porcelain", check=False)
    edit(repo)


def v_textconv_untracked_cache(repo):
    sh(repo, "config", "core.untrackedCache", "true")
    sh(repo, "status", "--porcelain")
    (repo / CHART / "templates/extra.yaml").write_text("kind: ConfigMap\n")


VECTORS = [v_clean, v_untracked, v_ignored, v_skip_worktree, v_assume_unchanged, v_ignore_stat,
           v_clean_filter, v_fsmonitor, v_textconv_untracked_cache]

print("git", subprocess.run(["git", "--version"], capture_output=True, text=True).stdout.strip())
for vector in VECTORS:
    repo, commit = fresh()
    try:
        vector(repo)
        status = sh(repo, "status", "--porcelain", check=False)
        try:
            report.checkout_identity(repo, commit)
            verdict = "ACCEPT"
        except report.Error as exc:
            verdict = f"REFUSE {exc}"
        changed = (repo / TARGET).read_text().endswith("# HIDDEN-CHANGE\n")
        print(f"{vector.__name__[2:]}: {verdict} | chart edited={changed} | plain status={'clean' if not status else 'dirty'}")
    finally:
        shutil.rmtree(repo, ignore_errors=True)
