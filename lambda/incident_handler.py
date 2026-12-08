"""
ShopOps Serverless Incident Handler (AWS Lambda)
Triggered via SNS when a CloudWatch Metric Alarm enters ALARM state.
1. Parses the CloudWatch Alarm JSON payload from the SNS event.
2. Logs a structured incident item into DynamoDB table `shopops-incidents`.
3. Archives the full incident report JSON object into Amazon S3.
"""

import json
import os
import uuid
from datetime import datetime, timezone
import boto3

dynamodb = boto3.resource("dynamodb")
s3 = boto3.client("s3")

INCIDENTS_TABLE = os.environ.get("INCIDENTS_TABLE", "shopops-incidents")
ARCHIVE_BUCKET = os.environ["ARCHIVE_BUCKET"]


def lambda_handler(event, context):
    table = dynamodb.Table(INCIDENTS_TABLE)
    processed = []

    for record in event.get("Records", []):
        sns_msg = record.get("Sns", {})
        raw_message = sns_msg.get("Message", "{}")
        subject = sns_msg.get("Subject", "ShopOps CloudWatch Alert")
        timestamp = sns_msg.get("Timestamp") or datetime.now(timezone.utc).isoformat()

        try:
            alarm_data = json.loads(raw_message)
        except json.JSONDecodeError:
            alarm_data = {"raw_message": raw_message}

        incident_id = str(uuid.uuid4())
        alarm_name = alarm_data.get("AlarmName", "unknown-alarm")
        new_state = alarm_data.get("NewStateValue", "ALARM")
        reason = alarm_data.get("NewStateReason", "Triggered via SNS")
        region = alarm_data.get("Region", os.environ.get("AWS_REGION", "us-east-1"))

        incident_item = {
            "id": incident_id,
            "timestamp": timestamp,
            "alarm_name": alarm_name,
            "state": new_state,
            "subject": subject,
            "reason": reason,
            "region": region,
            "raw_payload": alarm_data,
        }

        # 1. Persist structured incident record in DynamoDB
        table.put_item(
            Item={
                "id": incident_id,
                "timestamp": timestamp,
                "alarm_name": alarm_name,
                "state": new_state,
                "subject": subject,
                "reason": reason,
                "region": region,
                "s3_key": f"incidents/{timestamp[:10]}/{incident_id}.json",
            }
        )

        # 2. Archive complete JSON report in Amazon S3
        s3_key = f"incidents/{timestamp[:10]}/{incident_id}.json"
        s3.put_object(
            Bucket=ARCHIVE_BUCKET,
            Key=s3_key,
            Body=json.dumps(incident_item, indent=2, default=str),
            ContentType="application/json",
        )

        processed.append({"id": incident_id, "s3_key": s3_key, "alarm_name": alarm_name})

    return {
        "statusCode": 200,
        "body": json.dumps({"processed_incidents": processed}),
    }
