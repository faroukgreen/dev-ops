variable "aws_region" {
  description = "AWS region for ShopOps deployment"
  type        = string
  default     = "us-east-1"
}

variable "deployment_mode" {
  description = "Deployment mode: 'eks' for AWS Academy Learner Lab (managed EKS + ECR) or 'sandbox' for AWS Sandbox (k3s on EC2 + VPC registry)"
  type        = string
  default     = "eks"

  validation {
    condition     = contains(["eks", "sandbox"], var.deployment_mode)
    error_message = "deployment_mode must be either 'eks' or 'sandbox'."
  }
}

variable "project_name" {
  description = "Project prefix for tags and resource names"
  type        = string
  default     = "shopops"
}

variable "cluster_name" {
  description = "Kubernetes / EKS cluster name"
  type        = string
  default     = "eks-shopops"
}

variable "eks_version" {
  description = "Amazon EKS Kubernetes version"
  type        = string
  default     = "1.30"
}

variable "allowed_cidr" {
  description = "Operator public IP CIDR allowed for SSH, Jenkins UI, and Kubernetes API access"
  type        = string
  default     = "105.111.10.32/32"
}

variable "github_webhook_cidrs" {
  description = "Official GitHub Webhook IPv4 CIDRs allowed to reach Jenkins port 8080"
  type        = list(string)
  default = [
    "192.30.252.0/22",
    "185.199.108.0/22",
    "140.82.112.0/20",
    "143.55.64.0/20",
    "9.234.106.48/28",
    "9.234.98.160/28",
    "9.234.98.176/28"
  ]
}

variable "ssh_public_key_path" {
  description = "Path to local SSH public key registered in AWS EC2"
  type        = string
  default     = "~/.ssh/shopops-key.pub"
}

variable "github_repo_url" {
  description = "GitHub repository URL for Jenkins Multibranch/Pipeline checkout"
  type        = string
  default     = "https://github.com/GIt-BITu/DevOps.git"
}
