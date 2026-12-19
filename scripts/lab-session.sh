source scripts/lab-env.sh
exec 9>lab.lock
flock -n 9 || exit 2
test ! -f terraform.tfstate
grep -q '^Plan: 26 to add, 0 to change, 0 to destroy.' plan.log
cleanup() {
  echo "CLEANING $(date -u)"
  if test -s ../academy-delivery/terraform.tfstate; then
    export TF_VAR_revision="$(git rev-parse HEAD)"
    for attempt in 1 2 3; do
      if terraform -chdir=../academy-delivery destroy -input=false -lock-timeout=5m -parallelism=3 -auto-approve -no-color > "delivery-destroy-$attempt.log" 2>&1; then
        break
      fi
      sleep 15
    done
    terraform -chdir=../academy-delivery state list > delivery-remaining.log || return 1
    if test -s delivery-remaining.log; then
      echo "CHECK_DELIVERY_DESTROY"
      return 1
    fi
  fi
  for i in 1 2 3; do
    if terraform destroy -lock-timeout=5m -auto-approve -parallelism=5 -no-color > "destroy-$i.log" 2>&1; then
      terraform state list > remaining.log
      test ! -s remaining.log && echo "DESTROY_OK $(date -u)" && return 0
    fi
    sleep 25
  done
  echo CHECK_DESTROY
}
trap cleanup EXIT
echo "START $(date -u)"
terraform apply -parallelism=6 -input=false -no-color eks.tfplan > apply.log 2>&1 || { echo APPLY_ERROR; exit 1; }
echo "APPLY_OK $(date -u)"
for i in $(seq 1 270); do
  test ! -f finish || break
  sleep 15
done
