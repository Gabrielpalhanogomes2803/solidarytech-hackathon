source scripts/lab-env.sh
test -s terraform.tfstate
export KUBECONFIG="$root/terraform/academy-delivery/lab.kubeconfig"
name=$(terraform output -raw cluster)
aws eks update-kubeconfig --name "$name" --kubeconfig "$KUBECONFIG" > /dev/null
kubectl get nodes --no-headers | awk '{print $2,$5}'
python3 - <<'PY'
import json
from pathlib import Path
state=json.loads(Path('terraform.tfstate').read_text())
r={i["type"]: [x["attributes"] for x in i["instances"]] for i in state['resources']}
base=dict(map(str.strip,line.strip().split("=",1)) for line in Path('run.auto.tfvars').read_text().splitlines())
data={k:json.loads(base[k]) for k in ['db_password','account_id','admin_ip']}
data.update(external_runner=True,key_pem=Path("../../.tools/lab.key").read_text(),cert_pem=Path("../../.tools/lab.crt").read_text())
data.update(cluster=r['aws_eks_cluster'][0]['name'],eks_sg=r['aws_eks_cluster'][0]['vpc_config'][0]['cluster_security_group_id'],
 asg=r['aws_eks_node_group'][0]['resources'][0]['autoscaling_groups'][0]['name'],
 host=r['aws_db_instance'][0]['address'],vpc=r['aws_vpc'][0]['id'],subnets=[v['id'] for v in r['aws_subnet'][:2]])
Path('../academy-delivery/run.auto.tfvars.json').write_text(json.dumps(data))
PY
cd ../academy-delivery
export TF_VAR_revision="$(git rev-parse HEAD)"
export TF_VAR_enable=true
printf 'revision="%s"\n' "$TF_VAR_revision" > revision.auto.tfvars
terraform plan -no-color -input=false -out=delivery.tfplan > plan.log 2>&1
grep '^Plan:' plan.log
terraform show -json delivery.tfplan | python3 -c 'import sys,json
r=json.load(sys.stdin)["resource_changes"]
assert all(x["change"]["actions"] in (["create"],["no-op"],["update"]) for x in r)
print("Plano sem exclusões")'
if [ "${1:-}" = apply ]; then
  terraform apply -input=false -no-color delivery.tfplan > apply.log 2>&1
  grep 'Apply complete' apply.log
fi
