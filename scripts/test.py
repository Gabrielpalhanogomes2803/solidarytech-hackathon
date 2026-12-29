import json, time, uuid, os, boto3
from urllib.error import HTTPError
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
def pages(url):
    seen=[]
    while url:
        with urlopen("http://"+url,timeout=5) as r:
            part=json.load(r)
            assert len(part)<=2
            seen+=part
            link=r.headers["Link"]
            url=url.split("/")[0]+link[1:link.index(">")] if link else None
    return seen
for i in range(3):
    api("ngo:8081/ngos",dict(name="Teste",city="SP",cause="Educação",email=f"{i}-{email}"))
    api("volunteer:8083/volunteers",dict(name="Lab",email=f"{i}-{email}",ngo_id=key))
found=[n["id"] for n in pages("ngo:8081/ngos?limit=2")]
assert found==sorted(set(found),reverse=True) and key in found
found=[x["volunteer_id"] for x in pages(f"volunteer:8083/volunteers/{key}?limit=2")]
assert len(found)==len(set(found))==4 and v["volunteer_id"] in found, found
for bad in ("ngo:8081/ngos?limit=0","ngo:8081/ngos?limit=x","volunteer:8083/volunteers/1?limit=501","volunteer:8083/volunteers/1?limit=x"):
    try:
        urlopen("http://"+bad,timeout=5)
        raise AssertionError(bad)
    except HTTPError as e:
        assert e.code==400,(bad,e.code)
print("OK paginação de ONGs e voluntários")
q=boto3.client("sqs",region_name="us-east-1",endpoint_url="http://moto:5000")
for _ in range(5):
    msgs=q.receive_message(QueueUrl=os.environ["AWS_SQS_URL"],WaitTimeSeconds=2,MaxNumberOfMessages=10)
    if any(json.loads(x["Body"])["donor_name"]==email for x in msgs.get("Messages",[])):
        print("OK PostgreSQL, DynamoDB e evento SQS. Doação",d["id"])
        break
else:
    raise AssertionError("Evento ausente")
