import json, os, subprocess, sys, tempfile, copy, importlib.util, pathlib
sys.path.insert(0, ".")
spec = importlib.util.spec_from_file_location("lp", "scripts/checks/least_privilege.py"); lp = importlib.util.module_from_spec(spec); spec.loader.exec_module(lp)
from infrastructure.swift import http_adapter as h
base = lp.load("swift-least-privilege-valid.json")
def live():
    t = copy.deepcopy(base); p="a"*32; t["expected_project_id"]=p; t["profile"]["application_credential_id"]="b"*32
    for i in t["requests"]:
        i["scope_project_id"]=None if i["case"]=="anonymous_denied" else p
        i["target_project_id"]="c"*32 if i["case"]=="cross_project_denied" else p
        if i["case"] in ("write_denied","cross_project_denied"): i["same_token_control_status"]=200
    return t
# 1 duplicate rule set
r = lp.reader_access_rules("synthetic-project-cirrus")
for name, rules in (("[GET,GET]", [r[0], r[0]]), ("container-root path", [dict(r[0], path=r[0]["path"][:-3]), r[1]])):
    try: lp.validate_access_rules(rules, "synthetic-project-cirrus"); print("ACCEPTED", name)
    except lp.PolicyError: print("refused", name)
# 2 CLI robustness
d = tempfile.mkdtemp()
cases = {"unhashable case": (lambda t: t["requests"][0].__setitem__("case", ["x"])),
         "nested json": None, "status float 200.0": (lambda t: t["requests"][0].__setitem__("status", 200.0)),
         "control status 200.0": (lambda t: t["requests"][1].__setitem__("same_token_control_status", 200.0))}
for name, edit in cases.items():
    f = pathlib.Path(d, "x.json")
    if edit is None: f.write_text("["*200000)
    else:
        t = live(); edit(t); f.write_text(json.dumps(t))
    p = subprocess.run([sys.executable, "scripts/checks/least_privilege.py", "--live", str(f)], capture_output=True, text=True)
    print(f"CLI {name}: exit={p.returncode} traceback={'Traceback' in p.stderr} last={p.stderr.strip().splitlines()[-1][:100] if p.stderr.strip() else p.stdout.strip().splitlines()[-1][:80]}")
# 3 Keystone auth_url without /v3
os.umask(0o077)
cf = pathlib.Path(d, "cred.json")
for url in ("https://keystone.example/identity", "https://keystone.example/", "https://keystone.example/v2.0"):
    cf.write_text(json.dumps({"auth_type":"v3applicationcredential","auth_url":url,"application_credential_id":"synthetic-id","application_credential_secret":"synthetic-"+"s"})); cf.chmod(0o600)
    try:
        a = h.SwiftObjectAdapter.from_credential_file(cf, container="cirrus-photos", actor="recognition-worker", max_photo_bytes=10, storage_url="https://swift.example/v1/AUTH_"+"a"*32, project_id="a"*32, cafile=None)
        print("ACCEPTED auth_url", url, "->", a.provider.auth_url + "/auth/tokens")
    except ValueError as e: print("refused auth_url", url, e)
# 4 FIFO with S_ISREG and nlink
fifo = pathlib.Path(d, "fifo"); os.mkfifo(fifo, 0o600)
try: h._credential(fifo); print("ACCEPTED fifo")
except ValueError: print("refused fifo")
# 5 intermediate dir symlink
os.mkdir(pathlib.Path(d,"real")); real = pathlib.Path(d,"real","c.json"); real.write_text('{"a":1}'); real.chmod(0o600)
os.symlink(pathlib.Path(d,"real"), pathlib.Path(d,"lnk"))
try: h._credential(pathlib.Path(d,"lnk","c.json")); print("ACCEPTED parent-dir symlink (final component not a link)")
except ValueError: print("refused parent symlink")
