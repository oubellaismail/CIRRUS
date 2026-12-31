"""Observation mutants (from the dbbb1d0 round)."""


OBS = {
    "M01 accept bare/tagless imageID": (
        'IMAGE_ID = re.compile(r"[^\\s@]+@(sha256:[a-f0-9]{64})\\Z")',
        'IMAGE_ID = re.compile(r"(?:[^\\s@]+@)?(sha256:[a-f0-9]{64})\\Z")'),
    "M02 drop replica-agreement check": (
        "if len({(reference, digest, platform) for _, reference, _, digest, platform in identities}) != 1:",
        "if False:"),
    "M03 reference from status.image not spec": (
        'image, reference = state.get("imageID"), matches[0].get("image")',
        'image, reference = state.get("imageID"), state.get("image", matches[0].get("image"))'),
    "M04 drop updatedReplicas check": (
        'or status.get("updatedReplicas", 0) != desired):',
        '):'),
    "M05 drop availableReplicas check": (
        'if kind == "Deployment" and status.get("availableReplicas", 0) != desired:',
        'if False:'),
    "M06 drop StatefulSet revision check": (
        'if kind == "StatefulSet" and (not status.get("currentRevision")',
        'if False and (not status.get("currentRevision")'),
    "M07 accept any ReplicaSet in namespace": (
        'and _controller_uid(rs, "Deployment") == uid}',
        '}'),
    "M08 drop deletionTimestamp check in selection": (
        'if len(selected) != desired or any((pod.get("metadata") or {}).get("deletionTimestamp") for pod in selected):',
        'if len(selected) != desired:'),
    "M09 drop pod namespace filter": (
        'selected = [pod for pod in pods if (pod.get("metadata") or {}).get("namespace") == namespace\n                and _controller_uid',
        'selected = [pod for pod in pods if True\n                and _controller_uid'),
    "M10 single read in collect_images": (
        "return _compare_image_snapshots(_image_snapshot(reader), _image_snapshot(reader))",
        "s = _image_snapshot(reader); return _compare_image_snapshots(s, s)"),
    "M11 drop controller uid/generation comparison": (
        "if before[workload][0] != after[workload][0] or before[workload][2] != after[workload][2]:",
        "if before[workload][2] != after[workload][2]:"),
    "M12 drop controller identity check in snapshot": (
        'if controller.get("kind") != kind or meta.get("name") != name or meta.get("namespace") != namespace:',
        'if False:'),
    "M13 drop mount-stability call sites": (
        "    _require_stable_model_mounts(before, middle)\n", "    pass\n"),
    "M14 drop model hash before/after compare": (
        "if hashes_before != hashes_after:", "if False:"),
    "M15 drop replica model-hash agreement": (
        "if not hashes or any(item != hashes[0] for item in hashes[1:]):", "if not hashes:"),
    "M16 drop O_NOFOLLOW": ("os.O_RDONLY|os.O_NOFOLLOW", "os.O_RDONLY"),
    "M17 drop fstat change check": (
        "!=(after.st_ino,after.st_size,after.st_mtime_ns)", "!=(before.st_ino,before.st_size,before.st_mtime_ns)"),
    "M18 drop size cap": ("before.st_size>64000000", "False"),
    "M19 drop operatingSystem check": (
        'if node_info.get("operatingSystem") != "linux" or architecture not in PLATFORMS:',
        'if architecture not in PLATFORMS:'),
    "M20 drop readOnly mount check": (
        'or mounts[0].get("readOnly") is not True or', 'or'),
    "M21 drop leading-dash context check": (
        'if not isinstance(context, str) or not context or context.startswith("-"):',
        'if not isinstance(context, str) or not context:'),
    "M22 echo stderr in kubectl error": (
        'raise ObservationError(f"kubectl could not read {kind}; no report was produced")',
        'raise ObservationError(f"kubectl could not read {kind}: {result.stderr!r}")'),
    "M23 drop pod-hash key-set check": (
        "or not isinstance(data, dict) or set(data) != set(MODEL_FILES)".replace("or not", "not"),
        "not isinstance(data, dict)"),
    "M24 main prints before failure check (acceptanceEvidence True)": (
        '"acceptanceEvidence": False', '"acceptanceEvidence": True'),
    "M25 drop containerID check in observe": (
        "if not container_id:\n            raise", "if False:\n            raise"),
    "M26 drop restartCount from snapshot": (
        'state["containerID"], state["restartCount"])', 'state["containerID"], 0)'),
}

