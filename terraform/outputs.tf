output "deployment_mode" {
  value = var.deployment_mode
}

output "vpc_id" {
  value = aws_vpc.shopops.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "jenkins_public_ip" {
  value = aws_instance.jenkins.public_ip
}

output "jenkins_url" {
  value = "http://${aws_instance.jenkins.public_ip}:8080"
}

output "incidents_s3_bucket" {
  value = local.incidents_bucket_name
}

output "sns_topic_arn" {
  value = aws_sns_topic.alerts.arn
}

output "incident_lambda_name" {
  value = aws_lambda_function.incident_handler.function_name
}

output "cloudwatch_alarm_name" {
  value = aws_cloudwatch_metric_alarm.high_cpu.alarm_name
}

output "eks_cluster_name" {
  value = var.deployment_mode == "eks" ? aws_eks_cluster.shopops[0].name : null
}

output "ecr_ui_repository_url" {
  value = var.deployment_mode == "eks" ? aws_ecr_repository.ui[0].repository_url : null
}

output "k3s_master_public_ip" {
  value = var.deployment_mode == "sandbox" ? aws_instance.k3s_master[0].public_ip : null
}

output "k3s_master_private_ip" {
  value = var.deployment_mode == "sandbox" ? aws_instance.k3s_master[0].private_ip : null
}

output "k3s_worker_public_ip" {
  value = var.deployment_mode == "sandbox" ? aws_instance.k3s_worker[0].public_ip : null
}

output "k3s_worker_instance_id" {
  value = var.deployment_mode == "sandbox" ? aws_instance.k3s_worker[0].id : null
}

output "sandbox_ui_elb_url" {
  value = var.deployment_mode == "sandbox" ? "http://${aws_elb.retail_ui[0].dns_name}" : null
}

output "sandbox_registry_address" {
  value = var.deployment_mode == "sandbox" ? "${aws_instance.k3s_master[0].private_ip}:30500" : null
}
