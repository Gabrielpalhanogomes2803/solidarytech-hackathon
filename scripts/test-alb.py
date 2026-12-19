import os
import subprocess
import json
import sys
import time
import uuid

def api(path, payload=None):
    data = ["-H", "Content-Type: application/json", "-d", json.dumps(payload)] if payload else []
    cmd = ["curl", "-fsS", "--max-time", "10", "--cacert", os.path.join(os.path.dirname(__file__), "../.tools/lab.crt"),
           "--connect-to", "solidary.example.org:443:" + sys.argv[1] + ":443", "-w", "\\n%{http_code}",
           "https://solidary.example.org" + path] + data
    response = subprocess.check_output(cmd, text=True)
    body, status = response.rsplit("\n", 1)
    assert int(status) == (201 if payload else 200)
    return json.loads(body)

for retry in range(40):
    try:
        api("/ngos")
        api("/donations")
        api("/volunteers/1")
        break
    except (OSError, subprocess.CalledProcessError):
        if retry == 39:
            raise
        time.sleep(6)
email = uuid.uuid4().hex + "@example.org"
ngo = api("/ngos", dict(name="Teste", email=email, cause="Cultura", city="SP"))
key = ngo["id"]
assert any(n["email"] == email for n in api("/ngos"))
v = api("/volunteers", dict(ngo_id=key, email=email, name="Lab"))
assert any(x["volunteer_id"] == v["volunteer_id"] for x in api(f"/volunteers/{key}"))
d = api("/donations", dict(ngo_id=key, donor_name=email, amount=10))
assert any(x["id"] == d["id"] and x["status"] == "APPROVED" for x in api("/donations"))
print("ALB OK. ONG", key, "voluntário confirmado. Doação", d["id"], "APPROVED")
