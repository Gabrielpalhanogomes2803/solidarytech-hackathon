#!/usr/bin/env bash
# Somente leitura. Lista recursos do laboratório que ainda existem e podem gerar custo.
# Não depende do estado do Terraform: rode no CloudShell da Academy, em us-east-1.
# Uso: bash finops/varredura.sh [prefixo]     Saída 0 = nada encontrado, 1 = há recursos, 2 = consulta falhou.
set -uo pipefail
prefix=${1:-solidary-f5-}
export AWS_PAGER='' AWS_DEFAULT_REGION=${AWS_REGION:-us-east-1}
tmp=$(mktemp -d); n=0
aws sts get-caller-identity --query Arn --output text || exit 2
query() {
  local label=$1 ids; shift
  if ! ids=$(aws --cli-connect-timeout 10 --cli-read-timeout 30 "$@" --output text 2>&1); then
    echo "ERRO    $label: $(tail -1 <<< "$ids")"; return
  fi
  ids=$(tr '\t\n' '  ' <<< "$ids" | sed 's/None//g;s/^ *//;s/ *$//')
  if test -n "$ids"; then echo "EXISTE  $label: $ids"; else echo "ok      $label"; fi
}
# Consultas em paralelo, com a saída na ordem declarada.
check() { n=$((n + 1)); query "$@" > "$tmp/$(printf %02d $n)" & }
tag="Name=tag:Project,Values=SolidaryTech"
# A plataforma principal usa alguns nomes fora do prefixo: solidarytech/, SolidaryTechVolunteers e k8s-solidary.
check "EKS"            eks list-clusters --query "clusters[?starts_with(@,'$prefix')]"
check "RDS"            rds describe-db-instances --query "DBInstances[?starts_with(DBInstanceIdentifier,'$prefix')].DBInstanceIdentifier"
check "Snapshots RDS"  rds describe-db-snapshots --query "DBSnapshots[?starts_with(DBInstanceIdentifier,'$prefix')].DBSnapshotIdentifier"
check "ALB"            elbv2 describe-load-balancers --query "LoadBalancers[?starts_with(LoadBalancerName,'$prefix') || starts_with(LoadBalancerName,'k8s-solidary')].LoadBalancerName"
check "ECR"            ecr describe-repositories --query "repositories[?starts_with(repositoryName,'$prefix') || starts_with(repositoryName,'solidarytech/')].repositoryName"
check "DynamoDB"       dynamodb list-tables --query "TableNames[?starts_with(@,'$prefix') || starts_with(@,'SolidaryTech')]"
check "SQS"            sqs list-queues --queue-name-prefix "$prefix" --query 'QueueUrls'
check "Segredos"       secretsmanager list-secrets --query "SecretList[?starts_with(Name,'solidarytech-')].Name"
check "NAT"            ec2 describe-nat-gateways --filter "$tag" "Name=state,Values=pending,available,failed,deleting" --query 'NatGateways[].NatGatewayId'
check "IP elástico"    ec2 describe-addresses --filters "$tag" --query 'Addresses[].AllocationId'
check "VPC"            ec2 describe-vpcs --filters "$tag" --query 'Vpcs[].VpcId'
check "Launch template" ec2 describe-launch-templates --filters "$tag" --query 'LaunchTemplates[].LaunchTemplateName'
# O ensaio de 19/12 não marcava nós e volumes com Project. A tag do EKS cobre esse caso.
check "EC2 com tag"    ec2 describe-instances --filters "$tag" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[].Instances[].InstanceId'
check "EC2 do EKS"     ec2 describe-instances --filters "Name=tag:eks:cluster-name,Values=${prefix}*" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[].Instances[].InstanceId'
check "Volumes com tag" ec2 describe-volumes --filters "$tag" --query 'Volumes[].VolumeId'
check "Volumes soltos (conferir a origem)" ec2 describe-volumes --filters "Name=status,Values=available" --query 'Volumes[].VolumeId'
wait
result=$(cat "$tmp"/*); rm -r "$tmp"
printf '%s\n' "$result"
if test "$(grep -c . <<< "$result")" != "$n" || grep -q '^ERRO' <<< "$result"; then echo "Consulta incompleta. Não conclua que está limpo."; exit 2; fi
if grep -q '^EXISTE' <<< "$result"; then echo "Há recursos. Conferir antes de remover."; exit 1; fi
echo "Nenhum recurso encontrado nos serviços consultados. Chaves KMS e o bucket de estado não são verificados."
