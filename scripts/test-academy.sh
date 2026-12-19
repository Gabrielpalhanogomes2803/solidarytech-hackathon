source scripts/lab-env.sh
prefix="solidary-f5-$(awk -F'"' '/^run_id[[:space:]]*=/{print $2}' run.auto.tfvars)"
q=$(aws sqs get-queue-url --queue-name "$prefix-donations" --query QueueUrl --output text)
id="academy-$(openssl rand -hex 6)"
item=$(printf '{"volunteer_id":{"S":"%s"}}' "$id")
aws dynamodb put-item --table-name "$prefix-volunteers" --item "$item" --condition-expression 'attribute_not_exists(volunteer_id)'
test "$(aws dynamodb get-item --table-name "$prefix-volunteers" --key "$item" --consistent-read --query Item.volunteer_id.S --output text)" = "$id"
echo "DynamoDB real OK"
aws sqs send-message --queue-url "$q" --message-body "$id" --query MessageId --output text >/dev/null
test "$(aws sqs receive-message --queue-url "$q" --wait-time-seconds 10 --query 'Messages[0].Body' --output text)" = "$id"
echo "SQS real OK"
aws ec2 describe-vpcs --filters "Name=tag:Name,Values=$prefix" --query 'Vpcs[].Tags[?Key!=`Name`].[Key,Value]' --output text
aws rds describe-db-instances --db-instance-identifier "$prefix" --query 'DBInstances[0].[DBInstanceStatus,EngineVersion,PubliclyAccessible,StorageEncrypted]' --output text
aws eks describe-cluster --name "$prefix" --query 'cluster.[status,version]' --output text
