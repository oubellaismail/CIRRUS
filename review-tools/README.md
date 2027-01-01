# review-check: the reviewer's gate on GitHub-hosted runners

This branch (`review-runner` in `oubellaismail/CIRRUS`) holds only the reviewer's tooling. It
holds no CIRRUS code. Each run fetches `refs/pull/<pr>/head` from `nine11-tech/CIRRUS` with
full history and refuses to start if the head isn't exactly the `sha` you gave. It then runs
each selected check in its own job, so the checks run in parallel.

| Check | Command (in the PR checkout, `umask 022`) |
| --- | --- |
| `validate` | `make setup validate` |
| `ci` | `make ci` (locks, lint, secrets, tests; Docker for ruff and shellcheck) |
| `render-selftest` | `python3 -B scripts/checks/k8s_render.py --self-test` (Docker for Helm) |
| `suite` | `python3 -m unittest discover -s tests` |
| `extra` | `bash review-tools/<extra>`, only when `extra` is given |

The toolchain follows upstream's Foundation `validate` job:
- `ubuntu-24.04` with its system Python 3.12;
- the checksum-pinned Terraform 1.17.1;
- Docker from the runner;
- every action pinned by SHA.

The hash-locked Python packages are the same set as the local reference image (`cirrus-s0219:real`). They are installed in a venv outside the checkout, from these lock files: `tests/contracts`, `tests/kafka`, `services/attendance` and `services/recognition/experiments`.

The workflow has `contents: read` only, has no secrets and uses `persist-credentials: false`. It never runs on push or pull_request. The fork's Actions settings allow only the three pinned actions it uses, and every upstream workflow is disabled in the fork.

## Dispatch a run

```bash
gh workflow run review-check.yml -R oubellaismail/CIRRUS --ref review-runner \
  -f pr=216 -f sha=881bf4ae145f4a935098ff2c26733b576f6d6fb2 \
  -f checks=validate,ci,render-selftest,suite \
  -f extra=examples/focused-tests.sh -f tag=review-216-881bf4a
```

- `checks` defaults to all four. Pass `checks=none` to run only `extra`.
- `target` is `head` (default) or `merge`. `merge` merges the verified `sha` into the current tip of `base` (default `dev`) in the runner and tests that merge. It fails if they do not merge cleanly. (GitHub's `refs/pull/<pr>/merge` is not used: it can lag behind the base.)
- `tag` is free text that goes into the run name, so a session can find its own run.

## Find the run and wait for it

`gh workflow run` prints the new run's URL. The run ID is the last part of that URL. If you lost the URL, look the run up by its tag:

```bash
gh run list -R oubellaismail/CIRRUS -w review-check.yml -b review-runner -L 20 \
  --json databaseId,displayTitle,status,conclusion,url \
  --jq '.[] | select(.displayTitle | contains("review-216-881bf4a"))'
```

Then wait for it to finish:

```bash
gh run watch <run-id> -R oubellaismail/CIRRUS --exit-status
```

`--exit-status` makes `gh run watch` exit non-zero when the run fails.

## Read the results

- The run page's summary shows a table with one row per check: its exit code and the test counts read from the log.
- Each check job also adds the last lines of its log to the summary.

The `review-summary` artifact has `summary.md` and `summary.json`, with every check's exit code. Download it with:

```bash
gh run download <run-id> -R oubellaismail/CIRRUS -n review-summary -D /tmp/rc-<run-id>
```

- `result-<check>` artifacts hold the full log, `result.json` and the `git status --porcelain --ignored` output after the check.
- The exit codes come from the commands themselves, never through a pipe.
- The counts are for reading only and never decide pass or fail.
- The `summary` job fails if any check exited non-zero or recorded nothing, so the run's conclusion is the gate.

## Add an extra script

1. Add `review-tools/<area>/<name>.sh` on this branch and push it. Only this fork's `review-runner` branch; never upstream.
2. The script runs with `bash` in the PR checkout. These variables are set:
   - `REVIEW_SRC`: the checkout;
   - `REVIEW_TOOLS`: this folder;
   - `REVIEW_PR` and `REVIEW_SHA`.

   The venv is on `PATH`.
3. The script's exit code is the result. A mutant probe must say in its header that it is expected to exit non-zero, as `pr216/mutant-helper-true.sh` does. Exit code 3 there means the mutation could not be applied, not that the mutant was caught.
4. The script changes only its own job's checkout. The other checks run in separate jobs on clean checkouts.
5. Dispatch with `-f extra=<area>/<name>.sh`. Add `-f checks=none` to run the script alone.

## Known differences from the local reference run

The run was proven on PR #216 at `881bf4a` against the local reference: a fresh Linux clone in `cirrus-s0219:real` with uid 1000 and umask 022. All counts and exit codes match:
- focused tests 199 OK;
- `validate` 0;
- `ci` 0, with all four checks PASS;
- render self-test 0;
- suite 2318 tests, 246 skipped.

These differences remain:

| Difference | Runner | Reference | Effect |
| --- | --- | --- | --- |
| uid | 1001 | 1000 | Harmless at `881bf4a`: the counts are identical. A future test that hard-codes uid 1000 would differ. |
| Python | Ubuntu 3.12.3, the same as upstream Foundation | 3.12.13 | Same minor version and identical counts. Harmless. |
| Python packages | venv outside the checkout | global site-packages | The same four lock files and the same versions (psycopg 3.2.13, cv2 4.12.0, numpy 2.2.6). Harmless. |
| Git refs | only `refs/pull/<pr>/head`, full history (632 commits at `881bf4a`) | full clone with every upstream branch | The secret scan reads only `rev-list HEAD`, so it scans the same history. A future check that reads `--all` or `origin/*` would differ. |
| Environment | `CI` and `GITHUB_ACTIONS` set; `GITHUB_ENV`, `GITHUB_PATH`, `GITHUB_OUTPUT`, `GITHUB_STATE` and `GITHUB_STEP_SUMMARY` removed from the checked command | none | Identical counts at `881bf4a`. A test that branches on `CI` could behave differently here. |
| Docker | runner's Docker 28.0.4 (amd64); images pulled anonymously by digest on each run | Docker Desktop VM on an Intel Mac (amd64) | Lint and Helm run from the digest-pinned images in both. Anonymous pulls could hit rate limits; that shows up as a failing check, never a false pass. |
| Host `helm` | `/usr/local/bin/helm` (unpinned) on PATH | not present | Not used: `k8s_render.py` always runs Helm from the pinned image. |
| Timing | about 6 min wall for all checks in parallel (`ci` and `suite` about 5.5 min each) | sequential | Harmless. |
| Annotations | "Node.js 20 is deprecated" warning for the pinned checkout and upload-artifact | none | Harmless. Upstream pins the same checkout SHA. |

## Trust model

- The PR's own code runs in the check job as the runner user. A PR written to cheat could still change files that job later reads.
- The run is therefore independent evidence for code a reviewer has read, not a sandbox against hostile code.
- The run has no secrets and a read-only token, and it posts nothing anywhere.
- Each job's log echo is wrapped in `::stop-commands::`, so `::warning::` and similar lines printed by tests stay as plain text.
