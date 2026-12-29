"""Confere o token OIDC real do GitHub contra a confiança da role publisher criada pelo Terraform.

A assinatura é verificada com as chaves públicas do GitHub. A decisão da AWS é simulada: comparamos
as condições StringEquals da role. O token nunca é impresso. Uso: oidc.py (com id-token: write).
"""
import json, os, urllib.request

import boto3
import jwt

PREFIX = "token.actions.githubusercontent.com"
request = urllib.request.Request(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"] + "&audience=sts.amazonaws.com",
                                 headers={"Authorization": "Bearer " + os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
with urllib.request.urlopen(request, timeout=15) as r:
    token = json.load(r)["value"]
key = jwt.PyJWKClient(f"https://{PREFIX}/.well-known/jwks").get_signing_key_from_jwt(token)
claims = jwt.decode(token, key.key, algorithms=["RS256"], audience="sts.amazonaws.com", issuer=f"https://{PREFIX}")
print("Token real do GitHub, assinatura válida")
print("  iss:", claims["iss"], "\n  aud:", claims["aud"], "\n  sub:", claims["sub"])

iam = boto3.client("iam", region_name="us-east-1")
trust = iam.get_role(RoleName="solidarytech-fiap5-publisher")["Role"]["AssumeRolePolicyDocument"]["Statement"][0]
want = trust["Condition"]["StringEquals"]
assert trust["Action"] == "sts:AssumeRoleWithWebIdentity" and trust["Principal"]["Federated"].endswith("/" + PREFIX)
print("Role publisher exige:", want[PREFIX + ":sub"])


def accepts(sub):
    return want == {PREFIX + ":aud": claims["aud"], PREFIX + ":sub": sub}


main = f"repo:{claims['sub'].split(':')[1]}:ref:refs/heads/main"
assert accepts(main), f"a role recusaria a main: {main}"
print("ACEITO  main deste repositório, com o prefixo que o GitHub emitiu")
for label, sub in {"pull request": main.replace("ref:refs/heads/main", "pull_request"),
                   "outra branch": main.replace("/main", "/teste"),
                   "formato antigo, sem IDs": f"repo:{claims['repository']}:ref:refs/heads/main",
                   "outro repositório": "repo:outro@1/projeto@2:ref:refs/heads/main"}.items():
    assert not accepts(sub), f"a role aceitaria {label}"
    print("NEGADO ", label)
is_main = claims.get("ref") == "refs/heads/main" and claims["event_name"] != "pull_request"
assert accepts(claims["sub"]) == is_main
print("Token desta execução:", "ACEITO" if is_main else "NEGADO, como esperado fora da main")
