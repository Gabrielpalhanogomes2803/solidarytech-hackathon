source scripts/lab-env.sh
export KUBECONFIG="$root/terraform/academy-delivery/lab.kubeconfig"
cd ../academy-delivery
export TF_VAR_revision="$1"
export TF_VAR_enable="${2:-true}"
test "$(git rev-parse "$1^{commit}")" = "$1"
printf 'revision="%s"\n' "$TF_VAR_revision" > revision.auto.tfvars
terraform plan -lock-timeout=4m -input=false -no-color -out=revision.tfplan > revision.log 2>&1
grep '^Plan:' revision.log
terraform show -json revision.tfplan | python3 -c 'import sys,json
r=json.load(sys.stdin)["resource_changes"]
assert all(x["change"]["actions"] == ["no-op"] or (x["address"]=="helm_release.bootstrap" and x["change"]["actions"]==["update"]) for x in r)'
terraform apply -input=false -no-color revision.tfplan > revision-apply.log 2>&1
grep 'Apply complete' revision-apply.log
