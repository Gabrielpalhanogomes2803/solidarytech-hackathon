set -eu
rev=$1
bash scripts/lab-sync.sh "$rev"
source scripts/lab-env.sh
export KUBECONFIG="$root/terraform/academy-delivery/lab.kubeconfig"
cd ../academy-delivery
for i in $(seq 1 50); do
 status=$(kubectl -n argocd get application solidarytech-lab -o jsonpath='{.status.sync.revision} {.status.sync.status} {.status.health.status} {.status.operationState.phase}')
 if [ "$status" = "$rev Synced Healthy Succeeded" ]; then break; fi
 sleep 5
done
echo "$status"
test "$status" = "$rev Synced Healthy Succeeded"
kubectl -n solidarytech rollout status deploy/ngo --timeout=120s
kubectl -n solidarytech get deploy ngo -o jsonpath='{.spec.template.spec.containers[0].image}' | cut -d: -f2
echo
kubectl -n solidarytech get hpa
python3 "$root/scripts/test-alb.py" "$(terraform output -raw address)" 2>test-alb.log
