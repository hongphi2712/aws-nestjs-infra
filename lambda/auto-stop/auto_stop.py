"""
Lambda: auto-stop EC2 instances when idle.

Triggered by SNS from CloudWatch composite alarm (CPU < 5% / 2h for all 3 instances).
Idempotent: safe with concurrent invocations.
"""

import json
import os
import boto3
from botocore.exceptions import ClientError

PROJECT_NAME = os.environ.get("PROJECT_NAME", "bounty")
AWS_REGION = os.environ.get("TF_REGION", "ap-southeast-1")

ec2 = boto3.client("ec2", region_name=AWS_REGION)


def handler(event, context):
    try:
        response = ec2.describe_instances(
            Filters=[
                {"Name": "tag:Project", "Values": [PROJECT_NAME]},
                {"Name": "instance-state-name", "Values": ["running"]},
            ]
        )

        instance_ids = []
        for reservation in response["Reservations"]:
            for instance in reservation["Instances"]:
                instance_ids.append(instance["InstanceId"])

        if not instance_ids:
            print(f"No running instances for project={PROJECT_NAME}. No-op.")
            return {
                "statusCode": 200,
                "body": json.dumps({"message": "No running instances to stop", "stopped": []}),
            }

        print(f"Stopping {len(instance_ids)} instances: {instance_ids}")
        stop_response = ec2.stop_instances(InstanceIds=instance_ids, Force=False)
        stopping = [inst["InstanceId"] for inst in stop_response.get("StoppingInstances", [])]

        return {
            "statusCode": 200,
            "body": json.dumps({
                "message": f"Stopped {len(stopping)} instances",
                "stopped": stopping,
                "reason": "idle (CPU < 5% / 2h)",
            }),
        }

    except ClientError as e:
        error_msg = e.response.get("Error", {}).get("Message", str(e))
        print(f"Error: {error_msg}")
        return {"statusCode": 500, "body": json.dumps({"error": error_msg})}
