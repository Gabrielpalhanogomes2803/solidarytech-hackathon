"""Simula o EKS Pod Identity diante do Moto. Só para teste em cluster temporário.

Webhook (8443):  injeta em cada pod o token projetado e o endereço do agente, como o EKS faz.
Agente (80):     valida o token no Kubernetes e entrega credenciais temporárias da role associada.
Porteiro (5000): confere cada chamada na política IAM criada pelo Terraform e repassa ao Moto.

As associações vêm do plano do Terraform e as políticas, do IAM do Moto. O porteiro existe porque o
Moto não avalia recursos em SQS, DynamoDB e Secrets Manager. Limites: ele só entende Action e
Resource, sem Condition, e não verifica a assinatura das chamadas.
"""
import base64, json, os, re, ssl, threading, urllib.error, urllib.request
from fnmatch import fnmatchcase
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import boto3

MOTO = os.environ["MOTO"]
AUDIENCE = "pods.eks.amazonaws.com"
AGENT = "169.254.170.23"  # endereço do agente no EKS, aceito pelos SDKs
SA = "/var/run/secrets/kubernetes.io/serviceaccount"
LINKS = {f"{x['namespace']}:{x['service_account']}": x["role_arn"] for x in json.load(open(os.environ["ASSOCIACOES"]))}
kw = dict(region_name="us-east-1", endpoint_url=MOTO, aws_access_key_id="testing", aws_secret_access_key="testing")
iam, sts, sm = (boto3.client(n, **kw) for n in ("iam", "sts", "secretsmanager"))
sessions = {}  # access key -> namespace:service account


def many(value):
    return value if isinstance(value, list) else [value]


def policies(role):
    names = iam.list_role_policies(RoleName=role)["PolicyNames"]
    return [s for n in names for s in many(iam.get_role_policy(RoleName=role, PolicyName=n)["PolicyDocument"]["Statement"])]


def allowed(statements, action, resource):
    hit = [s["Effect"] for s in statements
           if any(fnmatchcase(action.lower(), a.lower()) for a in many(s["Action"]))
           and any(fnmatchcase(resource, r) for r in many(s["Resource"]))]
    return "Allow" in hit and "Deny" not in hit


def trusted(role):
    for s in many(iam.get_role(RoleName=role)["Role"]["AssumeRolePolicyDocument"]["Statement"]):
        if s["Effect"] == "Allow" and "pods.eks.amazonaws.com" in many(s["Principal"].get("Service", [])):
            return {"sts:AssumeRole", "sts:TagSession"} <= set(many(s["Action"]))
    return False


def log(*parts):
    print(*parts, flush=True)


class Base(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, code, body, headers=()):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        for k, v in headers or [("Content-Type", "application/json")]:
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def review(token):
    """Pergunta ao Kubernetes de quem é o token e se ele foi emitido para o Pod Identity."""
    body = {"apiVersion": "authentication.k8s.io/v1", "kind": "TokenReview", "spec": {"token": token, "audiences": [AUDIENCE]}}
    r = urllib.request.Request("https://kubernetes.default.svc/apis/authentication.k8s.io/v1/tokenreviews", json.dumps(body).encode(),
                               {"Content-Type": "application/json", "Authorization": "Bearer " + open(SA + "/token").read()})
    with urllib.request.urlopen(r, timeout=5, context=ssl.create_default_context(cafile=SA + "/ca.crt")) as x:
        status = json.load(x)["status"]
    if status.get("authenticated") and AUDIENCE in status.get("audiences", []):
        return status["user"]["username"].removeprefix("system:serviceaccount:")


class Agent(Base):
    def do_GET(self):
        account = review(self.headers.get("Authorization") or "") if self.path == "/v1/credentials" else None
        arn = LINKS.get(account)
        if not arn:
            log("AGENTE recusou", account or "token inválido")
            return self.reply(401, {"message": "sem associação"})
        role = arn.split("/")[-1]
        if not trusted(role):
            log("AGENTE recusou: a role não confia em", AUDIENCE, role)
            return self.reply(403, {"message": "role sem confiança"})
        c = sts.assume_role(RoleArn=arn, RoleSessionName=account.split(":")[1])["Credentials"]
        sessions[c["AccessKeyId"]] = account
        log("AGENTE credencial temporária", account, "->", role)
        self.reply(200, {"AccessKeyId": c["AccessKeyId"], "SecretAccessKey": c["SecretAccessKey"], "Token": c["SessionToken"],
                         "AccountId": "123456789012", "Expiration": c["Expiration"].strftime("%Y-%m-%dT%H:%M:%SZ")})


class Webhook(Base):
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["request"]
        spec, patch = req["object"]["spec"], []
        account = f"{req['namespace']}:{spec.get('serviceAccountName', 'default')}"
        if account in LINKS:
            mount = "/var/run/secrets/pods.eks.amazonaws.com/serviceaccount"
            env = {"AWS_CONTAINER_CREDENTIALS_FULL_URI": f"http://{AGENT}/v1/credentials",
                   "AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE": mount + "/eks-pod-identity-token",
                   # Daqui para baixo é só da simulação: leva as chamadas ao porteiro em vez da AWS.
                   "AWS_REGION": "us-east-1", "AWS_EC2_METADATA_DISABLED": "true", "AWS_ENDPOINT_URL": f"http://{AGENT}:5000",
                   "SQS_ENDPOINT": f"http://{AGENT}:5000", "AWS_SECRETSMANAGER_ENDPOINT": f"http://{AGENT}:5000"}
            for c in spec["containers"]:
                c["env"] = c.get("env", []) + [{"name": k, "value": v} for k, v in env.items()]
                c["volumeMounts"] = c.get("volumeMounts", []) + [{"name": "eks-pod-identity-token", "mountPath": mount, "readOnly": True}]
            volumes = spec.get("volumes", []) + [{"name": "eks-pod-identity-token", "projected": {"sources": [
                {"serviceAccountToken": {"audience": AUDIENCE, "expirationSeconds": 3600, "path": "eks-pod-identity-token"}}]}}]
            patch = [{"op": "add", "path": "/spec/containers", "value": spec["containers"]}, {"op": "add", "path": "/spec/volumes", "value": volumes}]
            log("WEBHOOK injetou o token em", account)
        self.reply(200, {"apiVersion": "admission.k8s.io/v1", "kind": "AdmissionReview", "response": {
            "uid": req["uid"], "allowed": True, "patchType": "JSONPatch", "patch": base64.b64encode(json.dumps(patch).encode()).decode()}})


def target_arn(service, data):
    if service == "secretsmanager":
        return sm.describe_secret(SecretId=data["SecretId"])["ARN"]
    name = data.get("QueueUrl", "").split("/")[-1] if service == "sqs" else "table/" + data.get("TableName", "")
    return f"arn:aws:{service}:us-east-1:123456789012:{name}"


class Gate(Base):
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        key = re.search(r"Credential=([^/]+)/", self.headers.get("Authorization") or "")
        account = sessions.get(key[1]) if key else None
        target = self.headers.get("X-Amz-Target") or "."
        service = {"AmazonSQS": "sqs", "DynamoDB_20120810": "dynamodb", "secretsmanager": "secretsmanager"}.get(target.split(".")[0], "desconhecido")
        action = f"{service}:{target.split('.')[-1]}"
        data = json.loads(body or b"{}")
        try:
            resource = target_arn(service, data)
        except Exception as e:
            log("NEGADO alvo não identificado", action, type(e).__name__)
            return self.reply(400, {"__type": "AccessDeniedException", "message": "alvo não identificado"})
        ok = bool(account) and allowed(policies(LINKS[account].split("/")[-1]), action, resource)
        log("PERMITIDO" if ok else "NEGADO", account or "sem-credencial", action, resource)
        if not ok:
            return self.reply(400, {"__type": "com.amazonaws#AccessDeniedException", "message": f"{account} não pode {action}"})
        headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "content-length", "accept-encoding")}
        try:
            r = urllib.request.urlopen(urllib.request.Request(MOTO, body, headers), timeout=15)
        except urllib.error.HTTPError as e:
            r = e
        self.reply(r.status, r.read(), [(k, v) for k, v in r.headers.items() if k.lower() in ("content-type", "x-amz-crc32", "x-amzn-requestid")])


if __name__ == "__main__":
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain("/tls/tls.crt", "/tls/tls.key")
    servers = [ThreadingHTTPServer(("0.0.0.0", port), handler) for port, handler in ((8443, Webhook), (80, Agent), (5000, Gate))]
    servers[0].socket = tls.wrap_socket(servers[0].socket, server_side=True)
    for s in servers[:-1]:
        threading.Thread(target=s.serve_forever, daemon=True).start()
    log("pronto")
    servers[-1].serve_forever()
