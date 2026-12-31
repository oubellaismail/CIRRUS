"""Mutation probe for PR #215 at 7f75683: one edit at a time, run both PR test modules, restore."""
import pathlib
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from obs_mutants import OBS  # noqa: E402

ROOT = pathlib.Path(sys.argv[1])
OBS_MOD = ROOT / "scripts/checks/runtime_provenance_observations.py"
REP_MOD = ROOT / "scripts/checks/runtime_provenance_report.py"

REP = {
    "R01 drop shallow-clone check": (
        'require(git(checkout, "rev-parse", "--is-shallow-repository") == "false", "a full checkout is required")',
        'pass'),
    "R02 drop repository-root check": (
        'require(Path(git(checkout, "rev-parse", "--show-toplevel")).resolve() == checkout,\n            "deployment checkout must be the repository root")',
        'pass'),
    "R03 drop clean-status check": (
        'require(not git(checkout, "status", "--porcelain", "--untracked-files=normal"),\n            "deployment checkout is not clean")',
        'pass'),
    "R04 accept any Helm description": (
        'info.get("description") in (commit, "Y=" + commit)', 'True'),
    "R05 drop Helm revision > 0 check": (
        'require(type(revision) is int and revision > 0, "Helm release revision is missing")', 'pass'),
    "R06 drop final checkout recheck": (
        '    checkout_identity(checkout, commit)\n    return {', '    return {'),
    "R07 drop final release/namespace recheck": (
        'require(release_identity(reader.helm_status(), commit) == release_before\n            and reader.get("namespace", name="cirrus")["metadata"]["uid"] == namespace_before,\n            "installation changed during collection")',
        'pass'),
    "R08 drop operator != witness": ('and value["operator"] != value["witness"]', ''),
    "R09 drop #61 evidenceReference check": (
        'reference.startswith("https://github.com/nine11-tech/CIRRUS/issues/61#issuecomment-")', 'True'),
    "R10 drop witnessedAt <= now": ('utc(value["witnessedAt"]) <= now', 'True'),
    "R11 check_pins result discarded": ("image_mismatches = check_pins(checkout, images)", "image_mismatches = []"),
    "R12 gateway uses current, not k3s_reference": (
        'pin.get("k3s_reference") if image["workload"] == "gateway" else pin.get("current")', 'pin.get("current")'),
    "R13 model mismatches never recorded": ("if models_after[ident] != expected_models[ident]]", "if False]"),
    "R14 drop models before == after": (
        'require(models_before == models_after, "model observation changed during collection")', 'pass'),
    "R15 drop envFrom/args check": (
        'require(not container.get("envFrom") and not container.get("args"), "worker startup configuration is not explicit")',
        'pass'),
    "R16 drop worker command check": (
        'require(not command or command == ["python3", "-B", "-m", "services.recognition.consumer"],\n                "unexpected worker entry point")',
        'pass'),
    "R17 drop STARTUP-in-log check": (
        'result.returncode == 0 and STARTUP.encode() in result.stdout', 'result.returncode == 0'),
    "R18 drop middle image compare": (
        '    observations._compare_image_snapshots(before, middle)\n', '    pass\n'),
    "R19 drop mount-stability calls (first)": (
        '    observations._require_stable_model_mounts(before, middle)\n', '    pass\n'),
    "R20 drop report-dir permission check": (
        'require(parent.stat().st_uid == os.geteuid() and not parent.stat().st_mode & 0o022,\n            "report directory must be owned by the operator and not writable by others")',
        'pass'),
    "R21 drop output-symlink check": (
        'require(not path.is_symlink(), "report output may not be a symlink")', 'pass'),
    "R22 drop fsync": ('            os.fsync(stream.fileno())\n', ''),
    "R23 drop output-outside-checkout check": (
        'require(not args.output.resolve().is_relative_to(args.checkout.resolve()), "report must be outside the deployment checkout")',
        'pass'),
    "R24 drop witness key-set equality": ('isinstance(value, dict) and set(value) == fields', 'isinstance(value, dict) and fields <= set(value)'),
    "R25 drop selected-model set check": (
        'require(len(selected) == len(observations.MODEL_FILES) and set(selected) == set(observations.MODEL_FILES),\n            "unexpected selected model set")',
        'pass'),
    "R26 drop factory check": (
        'require(not factory or (len(factory) == 1 and factory[0].get("value") == "services.recognition.runtime:build"\n                                and "valueFrom" not in factory[0]), "unexpected worker model factory")',
        'pass'),
    "R27 Helm status ignores deployed state": ('info.get("status") == "deployed" and ', ''),
    "R28 witness helmRevision not compared": ('and value["helmRevision"] == revision', ''),
    # From 024184d (R29-R31 removed with the window)
    "R32 Helm time accepts no offset": (r'(?:Z|[+-]\d{2}:\d{2})", deployed)', r'(?:Z|[+-]\d{2}:\d{2})?", deployed)'),
    "R33 GIT_* variables passed through": ('if not key.startswith("GIT_")}', "}"),
    "R34 witness hash over reserialized JSON": (
        "hashlib.sha256(witness_bytes).hexdigest()", "hashlib.sha256(json.dumps(witness, sort_keys=True).encode()).hexdigest()"),
    "R35 drop witness bytes == parsed check": (
        'require(isinstance(witness_bytes, bytes) and json.loads(witness_bytes) == witness,\n            "witness bytes do not match the parsed record")',
        'pass'),
    "R36 reference mismatches not recorded": (
        '(("digest", match.group(1)), ("reference", reference))', '(("digest", match.group(1)),)'),
    "R37 digest mismatches not recorded": (
        '(("digest", match.group(1)), ("reference", reference))', '(("reference", reference),)'),
    "R38 specific refusals collapsed to generic": (
        'SAFE_REFUSALS.get(str(exc), "incomplete, invalid or unstable observations")',
        '"incomplete, invalid or unstable observations"'),
    "R39 Helm time not converted to UTC": (".astimezone(timezone.utc)", ""),
    # New at f790aad
    "R40 helmLastDeployed not compared": ('and value["helmLastDeployed"] == deployed_raw', ''),
    "R41 helmLastDeployed compared after normalising": (
        'value["helmLastDeployed"] == deployed_raw', 'utc(value["helmLastDeployed"]) == utc(deployed_at)'),
    "R42 witnessedAt >= last_deployed dropped": (
        'require(utc(value["witnessedAt"]) >= utc(deployed_at).replace(microsecond=0),', 'require(True,'),
    "R43 ordering compared without second truncation": (
        'utc(deployed_at).replace(microsecond=0),', 'utc(deployed_at),'),
    "R44 ignored chart files not listed": ('"status", "--porcelain", "--ignored", "--untracked-files=all", "--",',
                                          '"status", "--porcelain", "--untracked-files=all", "--",'),
    "R45 chart status check dropped entirely": (
        'require(not git(checkout, "status", "--porcelain", "--ignored", "--untracked-files=all", "--",\n                    "infrastructure/kubernetes/charts")\n            and all(',
        'require(all('),
    "R46 ls-files -v check dropped": (
        '\n            and all(line.startswith("H ") for line in git(checkout, "ls-files", "-v").splitlines())', ''),
    "R47 assume-unchanged (lowercase h) accepted": ('line.startswith("H ")', 'line[:2].upper() == "H "'),
    "R48 skip-worktree (S) accepted": ('line.startswith("H ")', 'line[:1] in "HS"'),
    "R49 raw Helm time leaked into evidence": ('if key != "lastDeployedRaw"', 'if True'),
    "R50 chart checks limited to untracked (default) mode": ('"--untracked-files=all", "--",', '"--",'),
    # New at 7f75683
    "R51 repository fsmonitor honoured": ('"-c", "core.fsmonitor=false",\n', '\n'),
    "R52 untracked cache honoured": ('"-c", "core.untrackedCache=false", ', ''),
}


def run():
    return subprocess.run([sys.executable, "-B", "-m", "unittest", "tests.test_runtime_provenance_observations",
                           "tests.test_runtime_provenance_report"], cwd=ROOT, capture_output=True, text=True).returncode


print(f"baseline exit={run()}")
for module, table in ((OBS_MOD, OBS), (REP_MOD, REP)):
    original = module.read_text()
    for name, (old, new) in table.items():
        if original.count(old) != 1:
            print(f"{name}: NOT APPLIED (matches={original.count(old)})")
            continue
        module.write_text(original.replace(old, new))
        try:
            code = run()
        finally:
            module.write_text(original)
        print(f"{name}: {'KILLED' if code else 'SURVIVED'}", flush=True)
