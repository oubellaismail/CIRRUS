import subprocess, sys, pathlib
LP="scripts/checks/least_privilege.py"; HA="infrastructure/swift/http_adapter.py"
M=[
 ("write 401 accepted in fixture mode", LP, 'status={401, 403} if live else {403},\n                    scope_project=project_id, target_project=project_id', 'status={401, 403},\n                    scope_project=project_id, target_project=project_id'),
 ("cross-project 404 accepted live", LP, 'status={401, 403} if live else {403},\n                    scope_project=project_id, target_project=target', 'status={401, 403, 404} if live else {403},\n                    scope_project=project_id, target_project=target'),
 ("drop write same-token control", LP, 'if live and (type(write["same_token_control_status"]) is not int or write["same_token_control_status"] != 200):', 'if False:'),
 ("drop cross same-token control", LP, 'if live and (type(cross_project["same_token_control_status"]) is not int\n                 or cross_project["same_token_control_status"] != 200):', 'if False:'),
 ("anonymous 200 accepted", LP, 'authenticated=False, status={401, 403}', 'authenticated=False, status={200, 401, 403}'),
 ("access rules add PUT", LP, 'for method in ("GET", "HEAD")', 'for method in ("GET", "HEAD", "PUT")'),
 ("access rules add references", LP, 'for container in ("cirrus-photos",)', 'for container in ("cirrus-photos", "cirrus-references")'),
 ("drop count==1 (duplicates)", LP, '            or any(rules.count(rule) != 1 for rule in expected)):', '            ):'),
 ("drop rule key-set check", LP, 'or any(not isinstance(rule, dict) or set(rule) != {"service", "method", "path"}\n                   for rule in rules)', 'or any(not isinstance(rule, dict) for rule in rules)'),
 ("project id regex widened", LP, 'r"[A-Za-z0-9_-]{1,128}", project_id', 'r".{1,128}", project_id'),
 ("live appcred regex removed", LP, 'or not re.fullmatch(r"[0-9a-f]{32}", profile["application_credential_id"])', 'or False'),
 ("allow extra trace fields", LP, 'if not isinstance(item, dict) or set(item) != expected_fields:', 'if not isinstance(item, dict) or not expected_fields <= set(item):'),
 ("drop target != project", LP, 'isinstance(target, str) and target != project_id', 'isinstance(target, str)'),
 ("drop bool auth flag check", LP, 'if not isinstance(item["credential_authenticated"], bool):', 'if False:'),
 ("upload actor guard removed", HA, '        if self.actor != "attendance-uploader":\n            raise PermissionError("Swift write scope denied")\n', ''),
 ("inspect actor guard removed", HA, '        if self.actor != "attendance-uploader":\n            raise PermissionError("Swift reconciliation scope denied")\n', ''),
 ("loader O_NOFOLLOW removed", HA, 'os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK', 'os.O_RDONLY | os.O_NONBLOCK'),
 ("loader fstat->stat(path)", HA, 'info = os.fstat(fd)', 'info = os.stat(path)'),
 ("loader nlink check removed", HA, 'or info.st_nlink != 1', 'or False'),
 ("loader uid check removed", HA, 'info.st_uid != os.geteuid()', 'False'),
 ("loader st_size check removed", HA, '\n                or info.st_size > 16 * 1024):', '):'),
 ("loader S_ISREG removed", HA, 'not stat.S_ISREG(info.st_mode) or ', ''),
 ("loader mode 0644 allowed", HA, 'not in (0o400, 0o600)', 'not in (0o400, 0o600, 0o644)'),
 ("403 non-fatal on fetch", HA, None, None),
]
TESTS=["tests.test_least_privilege","tests.test_recognition_scoped_access","tests.test_swift_http_adapter","tests.test_recognition_worker","tests.test_recognition_consumer"]
src={p:pathlib.Path(p).read_text() for p in (LP,HA)}
for name,path,old,new in M:
    if old is None: continue
    text=src[path]
    if text.count(old)!=1: print(f"SKIP {name}: pattern count {text.count(old)}"); continue
    pathlib.Path(path).write_text(text.replace(old,new))
    r=subprocess.run([sys.executable,"-m","unittest",*TESTS],capture_output=True,text=True)
    pathlib.Path(path).write_text(text)
    last=[l for l in r.stderr.splitlines() if l.startswith(("FAILED","OK","Ran"))]
    print(f"{'KILLED' if r.returncode else 'SURVIVED'} exit={r.returncode} {name} :: {' '.join(last)}")
