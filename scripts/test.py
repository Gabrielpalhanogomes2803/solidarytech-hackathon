import json, time, uuid, os, boto3
from urllib.request import urlopen, Request
def api(path, data=None):
    req=Request("http://"+path, json.dumps(data).encode() if data else None,
                {"Content-Type":"application/json"})
    with urlopen(req,timeout=5) as response:
        assert response.status == (201 if data else 200)
        return json.load(response)
for host in ("ngo:8081","donation:8082","volunteer:8083"):
    for i in range(30):
        try:
            print(host,api(host+"/health"))
            assert api(host+"/ready")["status"]=="ready"
            break
        except OSError:
            if i==29: raise
            time.sleep(1)
email=uuid.uuid4().hex+"@example.org"
ngo=api("ngo:8081/ngos",dict(name="Teste",city="SP",cause="Educação",email=email))
assert any(n["email"]==email for n in api("ngo:8081/ngos"))
key=ngo["id"]
v=api("volunteer:8083/volunteers",dict(name="Lab",email=email,ngo_id=key))
assert any(x["volunteer_id"]==v["volunteer_id"] for x in api(f"volunteer:8083/volunteers/{key}"))
d=api("donation:8082/donations",dict(ngo_id=key,amount=15,donor_name=email))
assert any(x["id"]==d["id"] and x["status"]=="APPROVED" for x in api("donation:8082/donations"))
# Paginação: três doações novas, lidas de duas em duas pelo cabeçalho Link.
ids=[api("donation:8082/donations",dict(ngo_id=key,amount=1,donor_name=email))["id"] for _ in range(3)]
with urlopen("http://donation:8082/donations?limit=2",timeout=5) as r:
    first=[x["id"] for x in json.load(r)]
    link=r.headers["Link"]
assert first==ids[:0:-1] and link.endswith('rel="next"'), (first,link)
with urlopen("http://donation:8082"+link[1:link.index(">")],timeout=5) as r:
    assert [x["id"] for x in json.load(r)]==[ids[0],d["id"]]
with urlopen(f"http://donation:8082/donations?before_id={min(x['id'] for x in api('donation:8082/donations?limit=500'))}",timeout=5) as r:
    assert json.load(r)==[] and r.headers["Link"] is None
print("OK paginação de doações")
q=boto3.client("sqs",region_name="us-east-1",endpoint_url="http://moto:5000")
for _ in range(5):
    msgs=q.receive_message(QueueUrl=os.environ["AWS_SQS_URL"],WaitTimeSeconds=2,MaxNumberOfMessages=10)
    if any(json.loads(x["Body"])["donor_name"]==email for x in msgs.get("Messages",[])):
        print("OK PostgreSQL, DynamoDB e evento SQS. Doação",d["id"])
        break
else:
    raise AssertionError("Evento ausente")
