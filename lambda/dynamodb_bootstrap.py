"""
ShopOps DynamoDB Bootstrap Lambda (Sandbox Mode Helper)
Runs under LabRole (which has dynamodb:* permissions) to create or delete
the required DynamoDB tables (`shopops-carts` with GSI `idx_global_customerId`
and `shopops-incidents`) when the caller role lacks dynamodb:CreateTable.
"""

import json
import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.client("dynamodb")


def ensure_carts_table(table_name: str):
    try:
        dynamodb.describe_table(TableName=table_name)
        return f"{table_name}: already exists"
    except ClientError as exc:
        if exc.response["Error"]["Code"] != "ResourceNotFoundException":
            raise

    dynamodb.create_table(
        TableName=table_name,
        BillingMode="PAY_PER_REQUEST",
        AttributeDefinitions=[
            {"AttributeName": "id", "AttributeType": "S"},
            {"AttributeName": "customerId", "AttributeType": "S"},
        ],
        KeySchema=[{"AttributeName": "id", "KeyType": "HASH"}],
        GlobalSecondaryIndexes=[
            {
                "IndexName": "idx_global_customerId",
                "KeySchema": [{"AttributeName": "customerId", "KeyType": "HASH"}],
                "Projection": {"ProjectionType": "ALL"},
            }
        ],
    )
    dynamodb.get_waiter("table_exists").wait(TableName=table_name)
    return f"{table_name}: created"


def ensure_incidents_table(table_name: str):
    try:
        dynamodb.describe_table(TableName=table_name)
        return f"{table_name}: already exists"
    except ClientError as exc:
        if exc.response["Error"]["Code"] != "ResourceNotFoundException":
            raise

    dynamodb.create_table(
        TableName=table_name,
        BillingMode="PAY_PER_REQUEST",
        AttributeDefinitions=[{"AttributeName": "id", "AttributeType": "S"}],
        KeySchema=[{"AttributeName": "id", "KeyType": "HASH"}],
    )
    dynamodb.get_waiter("table_exists").wait(TableName=table_name)
    return f"{table_name}: created"


def delete_table_if_exists(table_name: str):
    try:
        dynamodb.delete_table(TableName=table_name)
        dynamodb.get_waiter("table_not_exists").wait(TableName=table_name)
        return f"{table_name}: deleted"
    except ClientError as exc:
        if exc.response["Error"]["Code"] == "ResourceNotFoundException":
            return f"{table_name}: not found"
        raise


def lambda_handler(event, context):
    action = event.get("action", "create")
    carts_table = event.get("carts_table", "shopops-carts")
    incidents_table = event.get("incidents_table", "shopops-incidents")

    if action == "delete":
        results = [
            delete_table_if_exists(carts_table),
            delete_table_if_exists(incidents_table),
        ]
    else:
        results = [
            ensure_carts_table(carts_table),
            ensure_incidents_table(incidents_table),
        ]

    return {"statusCode": 200, "body": json.dumps({"results": results})}
