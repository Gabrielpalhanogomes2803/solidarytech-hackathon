source scripts/lab-env.sh
tag=$(awk -F'"' '/^tag:/{print $2}' "$root/gitops/academy/values.yaml")
test -n "$tag"
prefix="solidary-f5-$(awk -F'"' '/^run_id[[:space:]]*=/{print $2}' run.auto.tfvars)"
registry="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.us-east-1.amazonaws.com"
export DOCKER_CONFIG=$(mktemp -d /dev/shm/solidary-docker.XXXXXXXX)
trap 'docker logout "$registry" >/dev/null 2>&1 || true; unlink "$DOCKER_CONFIG/config.json" 2>/dev/null || true; rmdir "$DOCKER_CONFIG" || true' EXIT
aws ecr get-login-password | docker login --username AWS --password-stdin "$registry" >/dev/null
for s in donation ngo volunteer; do
  image="$registry/$prefix/$s"
  docker tag "solidarytech-fiap5-$s:lab" "$image:$tag"
  docker push "$image:$tag" > "$s-push.log"
  aws ecr describe-images --repository-name "$prefix/$s" --image-ids imageTag="$tag" --query 'imageDetails[0].imageDigest' --output text
done
