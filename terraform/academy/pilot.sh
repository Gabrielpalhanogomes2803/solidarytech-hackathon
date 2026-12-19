#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
export AWS_DEFAULT_REGION=us-east-1 AWS_REGION=us-east-1 AWS_PAGER="" TF_IN_AUTOMATION=1
identity=$(aws sts get-caller-identity --query Arn --output text)
case "$identity" in arn:aws:sts::*:assumed-role/voclabs/*|arn:aws:sts::*:assumed-role/LabRole/*) ;; *) echo "Conta ou role não reconhecida"; exit 2;; esac
export TF_VAR_account_id=$(cut -d: -f5 <<< "$identity")
test ! -e terraform.tfstate || { echo "Use diretório novo. Confira o estado anterior."; exit 1; }
export TF_VAR_run_id=$(openssl rand -hex 4)
printf 'run_id = "%s"\naccount_id = "%s"\n' "$TF_VAR_run_id" "$TF_VAR_account_id" > run.auto.tfvars
terraform init -input=false -lockfile=readonly > init.log
terraform validate
terraform plan -no-color -input=false -out=pilot.tfplan > plan.log
grep '^Plan:' plan.log
terraform show -json pilot.tfplan | python3 -c 'import sys,json
r=json.load(sys.stdin)["resource_changes"]
assert len(r)==17 and all(x["change"]["actions"]==["create"] for x in r)'
test "$1" = "apply" || exit 0
cleanup(){
  terraform destroy -auto-approve -input=false -no-color > destroy.log || { echo "Verifique destroy.log"; exit 3; }
  grep 'Destroy complete' destroy.log
  test -z "$(terraform state list)" || exit 4
  echo "Estado vazio"
}
trap cleanup EXIT
terraform apply -input=false -no-color pilot.tfplan > apply.log
grep 'Apply complete' apply.log
q=$(terraform output -raw queue)
t=$(terraform output -raw table)
aws sqs send-message --queue-url "$q" --message-body "solidary-test" >/dev/null
test "$(aws sqs receive-message --queue-url "$q" --wait-time-seconds 10 --query 'Messages[0].Body' --output text)" = solidary-test
echo "SQS OK"
item='{"volunteer_id":{"S":"teste"}}'
aws dynamodb put-item --table-name "$t" --item "$item"
test "$(aws dynamodb get-item --consistent-read --table-name "$t" --key "$item" --query Item.volunteer_id.S --output text)" = teste
echo "DynamoDB OK"
for s in ngo donation volunteer; do aws ecr describe-repositories --repository-names "solidary-f5-$TF_VAR_run_id/$s" >/dev/null; done
echo "ECR OK"
v=$(terraform output -raw network)
test "$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$v" --query 'length(Subnets)' --output text)" = 6
echo "VPC OK"
