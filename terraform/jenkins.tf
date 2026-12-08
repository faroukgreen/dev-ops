# terraform/jenkins.tf — Jenkins CI/CD EC2 Server (t3.small + LabInstanceProfile)

resource "aws_security_group" "jenkins" {
  name        = "${var.project_name}-jenkins-sg"
  description = "Restricted access for Jenkins CI/CD server (Operator + GitHub Webhooks)"
  vpc_id      = aws_vpc.shopops.id

  ingress {
    description = "SSH access from operator IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  ingress {
    description = "Jenkins Web UI & GitHub Webhooks (port 8080)"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = concat([var.allowed_cidr], var.github_webhook_cidrs)
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-jenkins-sg"
  }
}

resource "aws_instance" "jenkins" {
  ami                         = data.aws_ssm_parameter.al2023_ami.value
  instance_type               = "t3.small"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.jenkins.id]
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

  user_data = templatefile("${path.module}/scripts/jenkins_userdata.sh.tftpl", {
    github_repo_url = var.github_repo_url
  })

  tags = {
    Name = "${var.project_name}-jenkins"
    Role = "ci-cd"
  }
}
