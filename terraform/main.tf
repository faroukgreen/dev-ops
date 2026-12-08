# terraform/main.tf — ShopOps AWS Foundation (Supports Learner Lab EKS & Sandbox EC2-k3s)

data "aws_caller_identity" "current" {}

data "aws_iam_role" "lab_role" {
  name = "LabRole"
}

data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_key_pair" "shopops" {
  key_name   = "${var.project_name}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# -----------------------------------------------------------------------------
# 1. Network Layer — VPC + 2 Public Subnets + IGW (No NAT Gateway -> Saves $35/mo)
# -----------------------------------------------------------------------------
resource "aws_vpc" "shopops" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_internet_gateway" "shopops" {
  vpc_id = aws_vpc.shopops.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.shopops.id
  cidr_block              = cidrsubnet(aws_vpc.shopops.cidr_block, 8, count.index + 1)
  availability_zone       = "${var.aws_region}${count.index == 0 ? "a" : "b"}"
  map_public_ip_on_launch = true

  tags = {
    Name                                        = "${var.project_name}-public-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
    "kubernetes.io/role/elb"                    = "1"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.shopops.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.shopops.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# -----------------------------------------------------------------------------
# 2A. EKS Mode Resources (AWS Academy Learner Lab)
# -----------------------------------------------------------------------------
resource "aws_ecr_repository" "ui" {
  count        = var.deployment_mode == "eks" ? 1 : 0
  name         = "retail-ui"
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_dynamodb_table" "carts" {
  count        = var.deployment_mode == "eks" ? 1 : 0
  name         = "shopops-carts"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  global_secondary_index {
    name            = "idx_global_customerId"
    hash_key        = "customerId"
    projection_type = "ALL"
  }
}

resource "aws_dynamodb_table" "incidents" {
  count        = var.deployment_mode == "eks" ? 1 : 0
  name         = "shopops-incidents"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }
}

resource "aws_eks_cluster" "shopops" {
  count    = var.deployment_mode == "eks" ? 1 : 0
  name     = var.cluster_name
  role_arn = data.aws_iam_role.lab_role.arn
  version  = var.eks_version

  vpc_config {
    subnet_ids              = aws_subnet.public[*].id
    endpoint_public_access  = true
    public_access_cidrs     = [var.allowed_cidr, "0.0.0.0/0"]
  }

  access_config {
    authentication_mode = "API_AND_CONFIG_MAP"
  }
}

resource "aws_eks_node_group" "workers" {
  count           = var.deployment_mode == "eks" ? 1 : 0
  cluster_name    = aws_eks_cluster.shopops[0].name
  node_group_name = "${var.project_name}-workers"
  node_role_arn   = data.aws_iam_role.lab_role.arn
  subnet_ids      = aws_subnet.public[*].id
  instance_types  = ["t3.medium"]

  scaling_config {
    desired_size = 2
    max_size     = 3
    min_size     = 1
  }

  depends_on = [aws_eks_cluster.shopops]
}

resource "aws_eks_addon" "ebs_csi" {
  count        = var.deployment_mode == "eks" ? 1 : 0
  cluster_name = aws_eks_cluster.shopops[0].name
  addon_name   = "aws-ebs-csi-driver"

  depends_on = [aws_eks_node_group.workers]
}

# -----------------------------------------------------------------------------
# 2B. Sandbox Mode Resources (k3s 2-Node Kubernetes on EC2 + ELB + DynamoDB Lambda)
# -----------------------------------------------------------------------------
resource "random_password" "k3s_token" {
  count   = var.deployment_mode == "sandbox" ? 1 : 0
  length  = 32
  special = false
}

resource "aws_security_group" "elb" {
  count       = var.deployment_mode == "sandbox" ? 1 : 0
  name        = "${var.project_name}-elb-sg"
  description = "Allow HTTP traffic to Retail Store Load Balancer"
  vpc_id      = aws_vpc.shopops.id

  ingress {
    description = "HTTP access to storefront"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "k8s" {
  count       = var.deployment_mode == "sandbox" ? 1 : 0
  name        = "${var.project_name}-k8s-sg"
  description = "Security group for k3s control-plane and worker nodes"
  vpc_id      = aws_vpc.shopops.id

  ingress {
    description = "Intra-VPC cluster communication (Pod CNI, registry, API)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [aws_vpc.shopops.cidr_block]
  }

  ingress {
    description     = "NodePort traffic from AWS Load Balancer"
    from_port       = 30080
    to_port         = 30080
    protocol        = "tcp"
    security_groups = [aws_security_group.elb[0].id]
  }

  ingress {
    description = "SSH access from operator IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  ingress {
    description = "Kubernetes API access from operator IP"
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  ingress {
    description = "NodePort access for UI/Grafana/Prometheus from operator IP"
    from_port   = 30000
    to_port     = 32767
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "k3s_master" {
  count                       = var.deployment_mode == "sandbox" ? 1 : 0
  ami                         = data.aws_ssm_parameter.al2023_ami.value
  instance_type               = "t3.medium"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.k8s[0].id]
  key_name                    = aws_key_pair.shopops.key_name
  iam_instance_profile        = "LabInstanceProfile"
  associate_public_ip_address = true

  root_block_device {
    volume_type = "gp2"
    volume_size = 30
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "optional"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/scripts/k3s_master_userdata.sh.tftpl", {
    k3s_token = random_password.k3s_token[0].result
  })

  tags = {
    Name = "${var.project_name}-k3s-master"
    Role = "k8s-control-plane"
  }
}

resource "aws_instance" "k3s_worker" {
  count                       = var.deployment_mode == "sandbox" ? 1 : 0
  ami                         = data.aws_ssm_parameter.al2023_ami.value
  instance_type               = "t3.medium"
  subnet_id                   = aws_subnet.public[1].id
  vpc_security_group_ids      = [aws_security_group.k8s[0].id]
  key_name                    = aws_key_pair.shopops.key_name
  iam_instance_profile        = "LabInstanceProfile"
  associate_public_ip_address = true

  root_block_device {
    volume_type = "gp2"
    volume_size = 30
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "optional"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/scripts/k3s_worker_userdata.sh.tftpl", {
    k3s_token         = random_password.k3s_token[0].result
    master_private_ip = aws_instance.k3s_master[0].private_ip
  })

  tags = {
    Name = "${var.project_name}-k3s-worker"
    Role = "k8s-worker"
  }
}

resource "aws_elb" "retail_ui" {
  count           = var.deployment_mode == "sandbox" ? 1 : 0
  name            = "${var.project_name}-ui-elb"
  subnets         = aws_subnet.public[*].id
  security_groups = [aws_security_group.elb[0].id]
  instances       = [aws_instance.k3s_master[0].id, aws_instance.k3s_worker[0].id]

  listener {
    instance_port     = 30080
    instance_protocol = "http"
    lb_port           = 80
    lb_protocol       = "http"
  }

  health_check {
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    target              = "TCP:30080"
    interval            = 15
  }

  tags = {
    Name = "${var.project_name}-ui-elb"
  }
}

# Sandbox DynamoDB table provisioning via LabRole Lambda
data "archive_file" "dynamodb_bootstrap_zip" {
  count       = var.deployment_mode == "sandbox" ? 1 : 0
  type        = "zip"
  source_file = "${path.module}/../lambda/dynamodb_bootstrap.py"
  output_path = "${path.module}/.build/dynamodb_bootstrap.zip"
}

resource "aws_lambda_function" "dynamodb_bootstrap" {
  count            = var.deployment_mode == "sandbox" ? 1 : 0
  function_name    = "${var.project_name}-dynamodb-bootstrap"
  role             = data.aws_iam_role.lab_role.arn
  handler          = "dynamodb_bootstrap.lambda_handler"
  runtime          = "python3.12"
  timeout          = 60
  filename         = data.archive_file.dynamodb_bootstrap_zip[0].output_path
  source_code_hash = data.archive_file.dynamodb_bootstrap_zip[0].output_base64sha256
}

resource "null_resource" "dynamodb_tables_sandbox" {
  count = var.deployment_mode == "sandbox" ? 1 : 0

  triggers = {
    function_name = aws_lambda_function.dynamodb_bootstrap[0].function_name
    region        = var.aws_region
  }

  provisioner "local-exec" {
    command = "aws lambda invoke --region ${self.triggers.region} --function-name ${self.triggers.function_name} --cli-binary-format raw-in-base64-out --payload '{\"action\":\"create\"}' /tmp/shopops-ddb-create.json && cat /tmp/shopops-ddb-create.json"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "aws lambda invoke --region ${self.triggers.region} --function-name ${self.triggers.function_name} --cli-binary-format raw-in-base64-out --payload '{\"action\":\"delete\"}' /tmp/shopops-ddb-delete.json && cat /tmp/shopops-ddb-delete.json || true"
  }

  depends_on = [aws_lambda_function.dynamodb_bootstrap]
}
