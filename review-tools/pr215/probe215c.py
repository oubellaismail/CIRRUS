"""Probe for PR #215 at 024184d: Helm last_deployed formats and the 30-minute window edges.

Go's encoding/json writes time.Time as RFC3339Nano (trailing zeros trimmed), with the
installing client's local offset, e.g. 2026-12-31T21:04:05.123456789+01:00.
"""
import sys
from datetime import datetime, timezone

sys.path.insert(0, sys.argv[1])
from scripts.checks import runtime_provenance_report as report  # noqa: E402

print("python", sys.version.split()[0])
Y = "ae45818cf5fcca7cc5d3bc69c3498864c1ecdc1c"


def status(ts):
    return {"name": "cirrus", "namespace": "cirrus", "version": 1,
            "info": {"status": "deployed", "description": "Y=" + Y, "last_deployed": ts}}


failures = 0
for ts in ("2026-12-31T21:04:05.123456789+01:00", "2026-12-31T20:04:05.1+00:00",
           "2026-12-31T20:04:05Z", "2026-12-31T20:04:05.000000001Z", "2026-12-31T15:04:05.5-05:00"):
    try:
        print("ACCEPT", ts, "->", report.release_identity(status(ts), Y)["lastDeployed"])
    except Exception as exc:  # report only
        failures += 1
        print("REFUSE", ts, "->", type(exc).__name__, exc)

# Window edges with a nanosecond Helm time, through witness_record's own check.
deployed = report.release_identity(status("2026-12-31T21:04:05.999999999+01:00"), Y)["lastDeployed"]
print("deployed(utc)", deployed)
for witnessed in ("2026-12-31T20:04:05Z", "2026-12-31T20:04:06Z", "2026-12-31T20:34:05Z", "2026-12-31T20:34:06Z"):
    delta = (report.utc(witnessed) - report.utc(deployed)).total_seconds()
    inside = 0 <= delta <= report.WITNESS_WINDOW_SECONDS
    print("witnessedAt", witnessed, "delta", delta, "inside" if inside else "OUTSIDE")

# Which Error messages in the module fall back to the generic stderr line?
import re  # noqa: E402
source = open(report.__file__, encoding="utf-8").read()
messages = set(re.findall(r'"([^"\n]{12,})"\)', source)) | set(re.findall(r'raise Error\("([^"]+)"\)', source))
generic = sorted(m for m in messages if m not in report.SAFE_REFUSALS and m[0].islower() and " " in m)
print("generic-only messages:", len(generic))
for message in generic:
    print("  ", message)
sys.exit(1 if failures else 0)
