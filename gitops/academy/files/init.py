import os, boto3, time, socket
for _ in range(60):
    try:
        socket.create_connection(("moto",5000),2).close()
        break
    except OSError:
        time.sleep(1)
def client(service):
    return boto3.client(service,region_name="us-east-1",endpoint_url="http://moto:5000")
client("sqs").create_queue(QueueName="donations")
db=client("dynamodb")
name=os.environ["AWS_DYNAMODB_TABLE"]
if name not in db.list_tables()["TableNames"]:
    db.create_table(TableName=name, BillingMode="PAY_PER_REQUEST",
        KeySchema=[dict(AttributeName="volunteer_id",KeyType="HASH")],
        AttributeDefinitions=[dict(AttributeName="volunteer_id",AttributeType="S")])
