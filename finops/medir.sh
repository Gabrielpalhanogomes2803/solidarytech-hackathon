#!/usr/bin/env bash
# Mede CPU, memória e latência com os limites que o chart da Academy define.
# Uso, na raiz e com as três imagens construídas: bash finops/medir.sh NOME [chart]
# Cria o projeto Compose solidary-carga e o remove ao final, com o volume descartável dele.
set -euo pipefail
name=${1:?informe um nome}; chart=${2:-gitops/academy}
out=finops/resultados/$name; mkdir -p "$out"
helm template medicao "$chart" > "$out/chart.tmp"
eval "$(python3 - "$out/chart.tmp" <<'PY'
import re, sys
for doc in open(sys.argv[1]).read().split("\n---"):
    if "kind: Deployment" in doc:
        svc = re.search(r"\n  name: (\w+)", doc)[1]
        if svc not in ("ngo", "donation", "volunteer"): continue
        cpu, mem = re.search(r"limits: \{cpu: (\w+), memory: (\d+)Mi\}", doc).groups()
        cpu = int(cpu[:-1]) / 1000 if cpu.endswith("m") else float(cpu)
        print(f"export {svc.upper()}_CPU={cpu} {svc.upper()}_MEM={mem}m")
PY
)"
unlink "$out/chart.tmp"
export DB_PASS; DB_PASS=$(openssl rand -hex 16)
dc() { docker compose -p solidary-carga --project-directory . -f compose.yaml -f finops/compose.carga.yaml --profile carga "$@"; }
sampler=
cleanup() { test -z "$sampler" || kill "$sampler" 2>/dev/null || true; dc down -v --timeout 3 >/dev/null 2>&1; }
trap cleanup EXIT
dc up -d ngo donation volunteer > "$out/compose.log" 2>&1 || { tail -20 "$out/compose.log"; exit 1; }
dc exec -T volunteer python /scripts/test.py
sleep 5
( while :; do
    t=$(date +%s)
    docker stats --no-stream --format "$t,{{.Name}},{{.CPUPerc}},{{.MemUsage}}" $(dc ps -q ngo donation volunteer db moto)
    echo "$t,conexoes,$(dc exec -T db psql -U postgres -Atc "select count(*) from pg_stat_activity where datname='donation_db'"),"
  done ) > "$out/amostras.csv" 2>/dev/null &
sampler=$!
sleep 8
date +%s > "$out/inicio"
dc run --rm -T k6 run --quiet --summary-export "/$out/k6.json" /finops/carga.js > "$out/k6.log" 2>&1 || echo "k6: limiar excedido ou erro, ver $out/k6.log"
kill "$sampler" 2>/dev/null || true; sampler=
echo "OOM: $(docker inspect -f '{{.Name}}={{.State.OOMKilled}}/{{.RestartCount}}' $(dc ps -aq ngo donation volunteer) | tr '\n' ' ')" | tee "$out/oom.txt"
python3 finops/resumo.py "$out" | tee "$out/resumo.md"
