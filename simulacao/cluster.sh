#!/usr/bin/env bash
# Sobe um cluster kind e exercita o chart principal (gitops/apps) sem alterá-lo: Argo CD, External
# Secrets, Pod Identity simulado, release, rollback e HPA. Roda depois de plataforma.sh, na mesma pasta.
# Uso: bash simulacao/cluster.sh PASTA. O Moto precisa escutar em 0.0.0.0:5000.
set -euo pipefail
out=$(cd "${1:?informe a pasta de plataforma.sh}" && pwd)
ev=$out/evidencias; mkdir -p "$ev"
export AWS_ENDPOINT_URL=http://127.0.0.1:5000 AWS_ACCESS_KEY_ID=testing AWS_SECRET_ACCESS_KEY=testing AWS_DEFAULT_REGION=us-east-1
export KUBECONFIG=$out/kubeconfig
ns="-n solidarytech"
say() { echo; echo "== $* ($(date -u +%T) UTC)"; }

say "Cluster temporário"
kind create cluster --name simulacao --wait 120s -q
node=simulacao-control-plane
host=$(docker network inspect kind -f '{{range .IPAM.Config}}{{.Gateway}} {{end}}' | tr ' ' '\n' | grep -m1 -F .)
docker exec $node ip addr add 169.254.170.23/32 dev lo
for s in ngo donation volunteer; do for v in v1 v2; do docker tag "solidarytech-fiap5-${s}:lab" "sim/solidarytech/${s}:$v"; images+=("sim/solidarytech/${s}:$v"); done; done
kind load docker-image -q --name simulacao "${images[@]}"
kubectl get nodes -o wide

say "Banco e Pod Identity simulados"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "$out/tls.key" -out "$out/tls.crt" -subj /CN=simulacao \
  -addext "subjectAltName=DNS:pod-identity.simulacao.svc,DNS:postgres.simulacao.svc" 2>/dev/null
kubectl create ns simulacao
kubectl -n simulacao create secret tls tls --cert "$out/tls.crt" --key "$out/tls.key"
kubectl -n simulacao create configmap pod-identity --from-file=simulacao/pod_identity.py --from-file="$out/associacoes.json"
master=$(jq -r .secret_ids.value.master "$out/saidas.json")
aws secretsmanager get-secret-value --secret-id "$master" --query SecretString --output text |
  jq -r '"POSTGRES_USER=\(.username)\nPOSTGRES_PASSWORD=\(.password)"' > "$out/rds.env"
kubectl -n simulacao create secret generic rds --from-env-file="$out/rds.env"; rm "$out/rds.env"
sed "s/HOST/$host/" simulacao/cluster.yaml | kubectl apply -f -
kubectl -n simulacao rollout status deploy/pod-identity --timeout=120s
kubectl apply -f - <<Y
apiVersion: admissionregistration.k8s.io/v1
kind: MutatingWebhookConfiguration
metadata: {name: pod-identity}
webhooks:
  - name: pod-identity.simulacao.svc
    admissionReviewVersions: [v1]
    sideEffects: None
    namespaceSelector: {matchExpressions: [{key: kubernetes.io/metadata.name, operator: In, values: [solidarytech, external-secrets]}]}
    rules: [{apiGroups: [""], apiVersions: [v1], operations: [CREATE], resources: [pods]}]
    clientConfig: {service: {name: pod-identity, namespace: simulacao, path: /}, caBundle: $(base64 -w0 < "$out/tls.crt")}
Y

say "Add-ons nas versões do Terraform"
version() { grep -A4 "chart *= \"$1\"" terraform/addons/main.tf | awk -F'"' '/version/{print $2; exit}'; }
helm upgrade --install metrics-server metrics-server --repo https://kubernetes-sigs.github.io/metrics-server/ --version "$(version metrics-server)" -n kube-system --set 'args={--kubelet-insecure-tls}' > /dev/null
helm upgrade --install external-secrets external-secrets --repo https://charts.external-secrets.io --version "$(version external-secrets)" -n external-secrets --create-namespace --set serviceAccount.name=external --set installCRDs=true --wait --timeout 4m > /dev/null
helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version "$(version argo-cd)" -n argocd --create-namespace --set dex.enabled=false --set notifications.enabled=false --wait --timeout 5m > /dev/null
helm list -A

say "Git local e Argo CD"
git_dir=$out/git/solidarytech-hackathon.git; work=$out/trabalho
git init -q --bare -b main "$git_dir"; git init -q -b main "$work"; cp -r gitops "$work/"
python3 simulacao/git_http.py "$out/git" 8900 & trap 'kill %1' EXIT
g() { git -C "$work" -c user.name=simulacao -c user.email=simulacao@example.invalid "$@"; }
release() { # Mesma troca feita pelo job publish da CI.
  sed -i "s/^tag:.*/tag: '$1'/" "$work/gitops/apps/values.yaml"; g commit -qam "Atualiza imagens para $1"; g push -q "$git_dir" main
}
queue=http://169.254.170.23:5000/123456789012/solidarytech-fiap5-donations
ids=$(jq -c .secret_ids.value "$out/saidas.json")
sed -i "s|^registry:.*|registry: sim|;s|^host:.*|host: postgres.simulacao.svc|;s|^queue:.*|queue: $queue|;s|^master:.*|master: $(jq -r .master <<<"$ids")|;s|^ngo:.*|ngo: $(jq -r .ngo <<<"$ids")|;s|^donation:.*|donation: $(jq -r .donation <<<"$ids")|" "$work/gitops/apps/values.yaml"
g add -A; release v1
sed "s|repoURL:.*|repoURL: http://$host:8900/solidarytech-hackathon.git|" gitops/cluster/application.yaml | kubectl apply -f -
state() { kubectl -n argocd get app solidarytech -o jsonpath='{.status.sync.revision} {.status.sync.status} {.status.health.status} {.status.operationState.phase}'; }
refresh() { kubectl -n argocd annotate app solidarytech argocd.argoproj.io/refresh=normal --overwrite > /dev/null; }
wait_app() { # Espera o commit atual ficar Synced e Healthy.
  local want t0=$SECONDS; want="$(g rev-parse HEAD) Synced Healthy fim"; refresh
  until [[ "$(state)" =~ ^${want% *}\ (Succeeded|Failed)$ ]]; do
    # Sem ALB, o Ingress nunca receberia endereço e o Argo CD ficaria em Progressing.
    kubectl $ns patch ingress solidarytech --subresource=status --type=merge -p '{"status":{"loadBalancer":{"ingress":[{"hostname":"alb.simulacao.invalid"}]}}}' >/dev/null 2>&1 || true
    if ((SECONDS - t0 > 240)); then
      echo "TEMPO ESGOTADO: $(state)"; kubectl -n argocd get app solidarytech -o json | jq '.status.resources, .status.conditions, .status.operationState.message'
      kubectl $ns get pods,externalsecret; kubectl $ns get events --sort-by=.lastTimestamp | tail -20; kubectl -n simulacao logs deploy/pod-identity | tail -40; return 1
    fi
    sleep 3
  done
  echo "Argo CD: $(state) em $((SECONDS - t0)) s"
}
images_now() { kubectl $ns get deploy -o custom-columns=SERVICO:.metadata.name,IMAGEM:.spec.template.spec.containers[0].image,PRONTOS:.status.readyReplicas; }
wait_app; images_now

say "Fluxo de negócio e permissões do Pod Identity" | tee "$ev/pod-identity.txt"
kubectl $ns exec -i deploy/volunteer -- python - <<'P' | tee -a "$ev/pod-identity.txt"
import json, os, uuid, urllib.request, boto3
from botocore.exceptions import ClientError
def api(url, body=None):
    r = urllib.request.Request("http://" + url, json.dumps(body).encode() if body else None, {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=10))
mail = uuid.uuid4().hex + "@example.invalid"
ngo = api("ngo/ngos", dict(name="Simulação", email=mail, cause="Teste", city="SP"))["id"]
v = api("volunteer/volunteers", dict(name="Simulação", email=mail, ngo_id=ngo))
assert any(x["volunteer_id"] == v["volunteer_id"] for x in api(f"volunteer/volunteers/{ngo}"))
d = api("donation/donations", dict(ngo_id=ngo, amount=10, donor_name=mail))
print("ONG", ngo, "| voluntário no DynamoDB | doação", d["id"], d["status"])
assert not [k for k in os.environ if k.startswith(("AWS_ACCESS", "AWS_SECRET_"))]
print("Sem chave fixa no pod. Método:", boto3.Session().get_credentials().method)
db, sqs = boto3.client("dynamodb"), boto3.client("sqs")
table = os.environ["AWS_DYNAMODB_TABLE"]
queue = os.environ["AWS_ENDPOINT_URL"] + "/123456789012/solidarytech-fiap5-donations"
for label, call in {"volunteer envia para a fila": lambda: sqs.send_message(QueueUrl=queue, MessageBody="x"),
                    "volunteer apaga item da tabela": lambda: db.delete_item(TableName=table, Key={"volunteer_id": {"S": "x"}}),
                    "volunteer lê outra tabela": lambda: db.scan(TableName="Outra")}.items():
    try:
        call()
    except ClientError as e:
        assert "AccessDenied" in e.response["Error"]["Code"], e
        print("NEGADO, como esperado:", label)
    else:
        raise SystemExit("deveria negar: " + label)
P
for _ in $(seq 10); do
  n=$(aws sqs get-queue-attributes --queue-url http://127.0.0.1:5000/123456789012/solidarytech-fiap5-donations --attribute-names ApproximateNumberOfMessages --query Attributes.ApproximateNumberOfMessages --output text)
  [ "$n" = 1 ] && break; sleep 1
done
[ "$n" = 1 ] && echo "Evento da doação na fila: $n" | tee -a "$ev/pod-identity.txt"
kubectl -n simulacao logs deploy/pod-identity | grep -E 'WEBHOOK|AGENTE|PERMITIDO|NEGADO' | sort | uniq -c | tee -a "$ev/pod-identity.txt"

load() { # nome, duração, requisições por segundo por serviço
  kubectl $ns delete pod "$1" --ignore-not-found > /dev/null
  kubectl $ns run "$1" --image=grafana/k6:1.3.0 --restart=Never --env="RATE=$3" --env="DUR=$2" -i --quiet -- run --quiet - <<'J'
import http from 'k6/http';
const one = (url) => ({ executor: 'constant-arrival-rate', rate: +__ENV.RATE, timeUnit: '1s', duration: __ENV.DUR, preAllocatedVUs: 40, maxVUs: 200, env: { URL: url } });
export const options = { discardResponseBodies: true, scenarios: { ngo: one('http://ngo/ngos?limit=20'), donation: one('http://donation/donations?limit=20'), volunteer: one('http://volunteer/health') } };
export default () => { http.get(__ENV.URL, { timeout: '5s' }); };
export const handleSummary = (d) => ({ stdout: `requisições ${d.metrics.http_reqs.values.count}, falhas ${d.metrics.http_req_failed.values.passes}, p95 ${d.metrics.http_req_duration.values['p(95)'].toFixed(1)} ms\n` });
J
}

say "Release v2 com tráfego" | tee "$ev/release-rollback.txt"
load trafego 60s 10 > "$out/trafego.txt" & traffic=$!
sleep 5; release v2; wait_app | tee -a "$ev/release-rollback.txt"; images_now | tee -a "$ev/release-rollback.txt"
wait $traffic; tee -a "$ev/release-rollback.txt" < "$out/trafego.txt"
grep -q 'falhas 0,' "$out/trafego.txt"

say "Release com defeito" | tee -a "$ev/release-rollback.txt"
release v3-inexistente; refresh
for _ in $(seq 40); do kubectl $ns get pods | grep -qE 'ErrImagePull|ImagePullBackOff' && break; sleep 3; done
kubectl $ns get pods | tee -a "$ev/release-rollback.txt"
kubectl $ns get pods | grep -qE '^schema.*(ErrImagePull|ImagePullBackOff)'
load defeito 10s 10 | tee "$out/defeito.txt" | tee -a "$ev/release-rollback.txt"
grep -q 'falhas 0,' "$out/defeito.txt"
echo "O Job de schema falhou antes e nenhum serviço saiu da v2:" | tee -a "$ev/release-rollback.txt"
images_now | tee -a "$ev/release-rollback.txt"
g revert --no-edit HEAD > /dev/null; g push -q "$git_dir" main
# A sincronização presa segura as próximas até o prazo do Job (300 s). Equivale a argocd app terminate-op.
kubectl -n argocd patch app solidarytech --type=merge -p '{"status":{"operationState":{"phase":"Terminating"}}}' > /dev/null
wait_app | tee -a "$ev/release-rollback.txt"

say "Rollback da v2 para a v1 pelo Git, com tráfego" | tee -a "$ev/release-rollback.txt"
load trafego 60s 10 > "$out/rollback.txt" & traffic=$!
sleep 5; g revert --no-edit "$(g log --format=%H -1 --grep='para v2$')" > /dev/null; g push -q "$git_dir" main
wait_app | tee -a "$ev/release-rollback.txt"; images_now | tee -a "$ev/release-rollback.txt"
[ "$(kubectl $ns get deploy -o jsonpath='{.items[*].spec.template.spec.containers[0].image}' | tr ' ' '\n' | grep -c ':v1$')" = 3 ]
wait $traffic; tee -a "$ev/release-rollback.txt" < "$out/rollback.txt"
grep -q 'falhas 0,' "$out/rollback.txt"
kubectl $ns exec deploy/volunteer -- python -c 'import json,urllib.request as u; d=json.load(u.urlopen("http://donation/donations")); assert d; print("Doações preservadas após o rollback:", len(d))' | tee -a "$ev/release-rollback.txt"
g log --format='%h %s' -5 | tee -a "$ev/release-rollback.txt"

say "HPA sob carga" | tee "$ev/hpa.txt"
for _ in $(seq 30); do kubectl $ns get hpa | grep -q unknown || break; sleep 4; done
{ echo antes; kubectl $ns get hpa; } | tee -a "$ev/hpa.txt"
load carga 100s 150 > "$out/carga.txt" & traffic=$!
for _ in $(seq 9); do sleep 11; { date -u +%T; kubectl $ns get hpa --no-headers; } | tee -a "$ev/hpa.txt"; done
wait $traffic; tee -a "$ev/hpa.txt" < "$out/carga.txt"
max=$(kubectl $ns get hpa -o jsonpath='{.items[*].status.desiredReplicas}' | tr ' ' '\n' | sort -n | tail -1)
echo "Maior número de réplicas: $max" | tee -a "$ev/hpa.txt"; [ "$max" -gt 2 ]
kubectl $ns get events --field-selector reason=SuccessfulRescale | tee -a "$ev/hpa.txt"
say "Simulação concluída"
