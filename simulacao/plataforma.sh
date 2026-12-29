#!/usr/bin/env bash
# Aplica terraform/platform no Moto e exporta o que as outras simulações usam.
# Uso: AWS_ENDPOINT_URL=http://127.0.0.1:5000 bash simulacao/plataforma.sh PASTA_VAZIA
# Só aceita endpoint local. Não acessa a AWS.
set -euo pipefail
out=${1:?informe uma pasta}
case "${AWS_ENDPOINT_URL:-}" in http://127.0.0.1:*|http://localhost:*) ;; *) echo "AWS_ENDPOINT_URL precisa ser local"; exit 2;; esac
export AWS_ACCESS_KEY_ID=testing AWS_SECRET_ACCESS_KEY=testing AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true TF_IN_AUTOMATION=1
mkdir -p "$out/tf"
cp terraform/platform/*.tf terraform/platform/.terraform.lock.hcl "$out/tf/"
printf 'terraform {\n  backend "local" {}\n}\n' > "$out/tf/backend_override.tf"
# O Moto não informa o grupo de segurança do cluster. Só aqui, a origem da regra do banco vira a rede da VPC.
cat > "$out/tf/sim_override.tf" <<'V'
resource "aws_security_group" "db" {
  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }
}
V
cat > "$out/tf/sim.auto.tfvars" <<'V'
account_id      = "123456789012"
zones           = ["us-east-1a", "us-east-1b"]
cluster_version = "1.35"
snapshot_suffix = "simulacao"
V
cd "$out/tf"
terraform init -no-color -input=false -lockfile=readonly ${TF_PLUGIN_DIR:+-plugin-dir="$TF_PLUGIN_DIR"} > ../init.log
# O Moto não implementa add-ons nem associações de Pod Identity do EKS. Esses dois tipos ficam só no plano.
targets=$(grep -hoE '^resource "[a-z0-9_]+" "[a-z0-9_]+"' ./*.tf | tr -d '"' | awk '{print $2"."$3}' | grep -vE '^aws_eks_(addon|pod_identity_association)\.' | sort -u | sed 's/^/-target=/')
# shellcheck disable=SC2086
terraform apply -auto-approve -no-color -input=false $targets > ../apply.log 2>&1 || { grep -A6 'Error' ../apply.log; exit 1; }
grep 'Apply complete' ../apply.log
# As associações saem do plano, com namespace, service account e role definidos pelo Terraform.
terraform plan -no-color -input=false -out=resto.tfplan > ../plan.log
terraform show -json resto.tfplan > ../plano.json
terraform output -json > ../saidas.json
python3 - .. <<'PY'
import json, sys
from pathlib import Path
out = Path(sys.argv[1])
changes = json.loads((out / "plano.json").read_text())["resource_changes"]
new = [c for c in changes if c["change"]["actions"] == ["create"]]
kinds = {c["type"] for c in new}
expected = {"aws_eks_addon", "aws_eks_pod_identity_association"}
assert kinds == expected, f"diferença inesperada no plano: {kinds ^ expected}"
# O Moto devolve campos a mais nestes dois recursos, e o Terraform tenta corrigi-los.
drift = {c["address"] for c in changes if c["change"]["actions"] not in (["create"], ["no-op"], ["read"])}
assert drift <= {"aws_launch_template.nodes", "aws_eks_node_group.main"}, f"divergência inesperada: {drift}"
links = [{k: c["change"]["after"][k] for k in ("namespace", "service_account", "role_arn")} for c in new if c["type"].endswith("association")]
(out / "associacoes.json").write_text(json.dumps(links, indent=1))
print(len(links), "associações de Pod Identity no plano:", ", ".join(f"{x['namespace']}/{x['service_account']}" for x in links))
PY
