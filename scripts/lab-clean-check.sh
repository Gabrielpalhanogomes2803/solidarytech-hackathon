source scripts/lab-env.sh
prefix="solidary-f5-$(awk -F'"' '/^run_id[[:space:]]*=/{print $2}' run.auto.tfvars)"
test "$prefix" != solidary-f5-
test -z "$(terraform state list)"
test -z "$(terraform -chdir=../academy-delivery state list)"
check(){
 label=$1; shift
 count=$(aws "$@" --output text)
 echo "$label $count"
 test "$count" = 0
}
check EKS eks list-clusters --query "length(clusters[?@=='$prefix'])"
check RDS rds describe-db-instances --query "length(DBInstances[?DBInstanceIdentifier=='$prefix'])"
check ALB elbv2 describe-load-balancers --query "length(LoadBalancers[?LoadBalancerName=='$prefix'])"
check ECR ecr describe-repositories --query "length(repositories[?starts_with(repositoryName,'$prefix/')])"
check VPC ec2 describe-vpcs --filters "Name=tag:Name,Values=$prefix" --query 'length(Vpcs)'
check DynamoDB dynamodb list-tables --query "length(TableNames[?@=='$prefix-volunteers'])"
check SQS sqs list-queues --queue-name-prefix "$prefix" --query 'length(QueueUrls || `[]`)'
check snapshots rds describe-db-snapshots --query "length(DBSnapshots[?DBInstanceIdentifier=='$prefix'])"
echo "Cleanup verified"
