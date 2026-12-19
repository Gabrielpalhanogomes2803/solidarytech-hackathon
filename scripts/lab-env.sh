set -euo pipefail
umask 077
root=$PWD
export PATH="$root/.tools:$root/.tools/bin:$PATH" AWS_SHARED_CREDENTIALS_FILE="$(cat .tools/active-lab)/credentials" AWS_CONFIG_FILE=/dev/null AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER='' AWS_EC2_METADATA_DISABLED=true TF_PLUGIN_CACHE_DIR="$root/.tools/providers" TF_IN_AUTOMATION=1
unset AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
aws sts get-caller-identity --query Arn --output text | grep -q ':assumed-role/voclabs/'
cd terraform/academy-eks
