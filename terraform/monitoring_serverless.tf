# terraform/monitoring_serverless.tf — S3 Archive + SNS + Python Lambda + CloudWatch Alarm

locals {
  incidents_bucket_name = "${var.project_name}-incidents-${data.aws_caller_identity.current.account_id}"
}

# Managed via AWS CLI provisioner to avoid VocLabPolicy1 explicit deny on s3:GetBucketObjectLockConfiguration
resource "null_resource" "incidents_bucket" {
  triggers = {
    bucket_name = local.incidents_bucket_name
    region      = var.aws_region
  }

  provisioner "local-exec" {
    interpreter = ["C:/Program Files/Git/bin/bash.exe", "-c"]
    command = <<-EOT
      aws s3api head-bucket --bucket ${self.triggers.bucket_name} 2>/dev/null || \
        aws s3api create-bucket --bucket ${self.triggers.bucket_name} --region ${self.triggers.region}
      aws s3api put-public-access-block --bucket ${self.triggers.bucket_name} \
        --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    EOT
  }

  provisioner "local-exec" {
    interpreter = ["C:/Program Files/Git/bin/bash.exe", "-c"]
    when    = destroy
    command = "aws s3 rb s3://${self.triggers.bucket_name} --force || true"
  }
}

resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts"
}

data "archive_file" "incident_lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/incident_handler.py"
  output_path = "${path.module}/.build/incident_handler.zip"
}

resource "aws_lambda_function" "incident_handler" {
  function_name    = "${var.project_name}-incident-handler"
  role             = data.aws_iam_role.lab_role.arn
  handler          = "incident_handler.lambda_handler"
  runtime          = "python3.12"
  timeout          = 30
  filename         = data.archive_file.incident_lambda_zip.output_path
  source_code_hash = data.archive_file.incident_lambda_zip.output_base64sha256

  environment {
    variables = {
      INCIDENTS_TABLE = "shopops-incidents"
      ARCHIVE_BUCKET  = local.incidents_bucket_name
    }
  }

  depends_on = [null_resource.incidents_bucket]
}

resource "aws_lambda_permission" "allow_sns" {
  statement_id  = "AllowExecutionFromSNS"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.incident_handler.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.alerts.arn
}

resource "aws_sns_topic_subscription" "incident_lambda" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.incident_handler.arn
}

resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-worker-high-cpu"
  alarm_description   = "Triggers when ShopOps Kubernetes worker node CPU exceeds 75%"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  threshold           = 75
  treat_missing_data  = "notBreaching"

  dimensions = var.deployment_mode == "sandbox" ? {
    InstanceId = aws_instance.k3s_worker[0].id
  } : {
    AutoScalingGroupName = aws_eks_node_group.workers[0].resources[0].autoscaling_groups[0].name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}
