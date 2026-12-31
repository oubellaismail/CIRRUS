import subprocess, sys, pathlib
LP="scripts/checks/least_privilege.py"; HA="infrastructure/swift/http_adapter.py"
M=[("v3 check removed", HA, '        if not _endpoint(credential["auth_url"]).path.rstrip("/").endswith("/v3"):\n            raise ValueError("Keystone application credentials require an HTTPS v3 URL")\n', ''),
   ("v3 endswith->contains", HA, '.path.rstrip("/").endswith("/v3")', '.path.rstrip("/").__contains__("/v3")'),
   ("v3 no rstrip", HA, '.path.rstrip("/").endswith("/v3")', '.path.endswith("/v3")'),
   ("drop isinstance(case,str) guard", LP, 'and isinstance(item.get("case"), str)\n                and item["case"] in', 'and item["case"] in'),
   ("drop TypeError catch", LP, 'UnicodeError, TypeError, RecursionError)', 'UnicodeError, RecursionError)'),
   ("drop RecursionError catch", LP, 'UnicodeError, TypeError, RecursionError)', 'UnicodeError, TypeError)'),
   ("drop both new guards", LP, None, None)]
T=["tests.test_least_privilege","tests.test_swift_http_adapter","tests.test_recognition_scoped_access"]
for name,path,old,new in M:
    t=pathlib.Path(path).read_text()
    if old is None:
        n=t.replace('and isinstance(item.get("case"), str)\n                and item["case"] in','and item["case"] in').replace('UnicodeError, TypeError, RecursionError)','UnicodeError, RecursionError)')
    else:
        if t.count(old)!=1: print("SKIP",name,t.count(old)); continue
        n=t.replace(old,new)
    pathlib.Path(path).write_text(n)
    r=subprocess.run([sys.executable,"-m","unittest",*T],capture_output=True,text=True)
    pathlib.Path(path).write_text(t)
    print("KILLED" if r.returncode else "SURVIVED", r.returncode, name, r.stderr.strip().splitlines()[-1])
