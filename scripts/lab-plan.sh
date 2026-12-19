source scripts/lab-env.sh
test ! -f terraform.tfstate && test ! -f run.auto.tfvars || exit 1
ip=$(curl -4fsS https://checkip.amazonaws.com)
account=$(aws sts get-caller-identity --query Account --output text)
role(){ aws iam list-roles --query "Roles[?contains(RoleName, 'LabEks${1}Role')].Arn" --output text; }
cluster=$(role Cluster); node=$(role Node)
test -n "$cluster" && test -n "$node"
printf 'account_id="%s"\nrun_id="%s"\nadmin_ip="%s"\ncluster_role="%s"\nnode_role="%s"\ndb_password="%s"\n' "$account" "$(openssl rand -hex 4)" "$ip" "$cluster" "$node" "$(openssl rand -hex 20)" > run.auto.tfvars
echo "external_runner=true" >> run.auto.tfvars
terraform init -lockfile=readonly -input=false > init.log
terraform validate -no-color
terraform plan -no-color -input=false -out=eks.tfplan > plan.log
grep -E '^Plan:|^  # ' plan.log
