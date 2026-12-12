# ShopOps â€” Automated Deployment of an E-Commerce Platform on AWS

**University of Constantine 2 â€¢ NTIC Faculty â€¢ DevOps & AWS Cloud Module**  
**Team:** boulakroune-abderraouf/Benamer-farouk 
**Upstream Reference:** [`aws-containers/retail-store-sample-app`](https://github.com/aws-containers/retail-store-sample-app)

---

## Architecture Overview

ShopOps deploys a 5-microservice e-commerce platform (`ui`, `catalog`, `carts`, `orders`, `checkout`) with hybrid persistence (in-cluster MySQL, PostgreSQL, RabbitMQ, Redis + managed AWS DynamoDB `shopops-carts`), automated CI/CD via GitHub Webhooks and Jenkins, full Kubernetes observability (`kube-prometheus-stack` + Alertmanager), serverless CloudWatch incident remediation (SNS â†’ Python Lambda â†’ DynamoDB + S3), HPA autoscaling, and strict AWS Academy FinOps controls.

![ShopOps Architecture](docs/screenshots/5830030939248070995.jpg)

### Dual-Mode Infrastructure (`eks` vs `sandbox`)
Because AWS Academy environments vary between **AWS Academy Sandbox** (which permits EC2, VPC, ELB, S3, SNS, Lambda, CloudWatch, and DynamoDB via `LabRole`, while restricting `eks:CreateCluster` and `ecr:CreateRepository`) and **AWS Academy Learner Lab** (which permits managed EKS and ECR), [`terraform/`](terraform/) supports both modes cleanly via `var.deployment_mode`:

| Mode | Compute & Kubernetes | Container Registry | Storage Class |
| :--- | :--- | :--- | :--- |
| `eks` (Learner Lab) | Amazon EKS v1.30 + 2 `t3.medium` nodes (`LabRole`) | Amazon ECR (`retail-ui`) | `gp3` (`aws-ebs-csi-driver`) |
| `sandbox` (Testing) | 2-node k3s cluster on EC2 `t3.medium` (`LabInstanceProfile`) + AWS ELB | In-VPC private registry (`:30500`) | `local-path` (`gp2` 30 GB root) |

---

## Repository Layout

```text
.
â”œâ”€â”€ Jenkinsfile                     # Automated CI/CD: Build -> Trivy Scan -> Push -> K8s Rollout
â”œâ”€â”€ terraform/
â”‚   â”œâ”€â”€ backend.tf                  # S3 remote state backend (shopops-tfstate-092942940327)
â”‚   â”œâ”€â”€ versions.tf                 # Terraform >= 1.9, AWS ~> 5.70
â”‚   â”œâ”€â”€ variables.tf                # Mode selector, restricted CIDR, GitHub webhook CIDRs
â”‚   â”œâ”€â”€ main.tf                     # VPC (no NAT GW), EKS / k3s cluster, DynamoDB, ECR
â”‚   â”œâ”€â”€ jenkins.tf                  # Jenkins EC2 (t3.small + LabInstanceProfile + restricted SG)
â”‚   â”œâ”€â”€ monitoring_serverless.tf    # S3 archive, SNS topic, Python Lambda, CloudWatch CPU alarm
â”‚   â”œâ”€â”€ outputs.tf                  # Endpoints, IPs, bucket, SNS, Lambda, and ELB URLs
â”‚   â”œâ”€â”€ sandbox.tfvars / eks.tfvars # Environment variable presets
â”‚   â””â”€â”€ scripts/*.tftpl             # EC2 user-data bootstrap scripts
â”œâ”€â”€ lambda/
â”‚   â”œâ”€â”€ incident_handler.py         # SNS -> DynamoDB (shopops-incidents) + S3 JSON archive
â”‚   â””â”€â”€ dynamodb_bootstrap.py       # LabRole DynamoDB table bootstrap for sandbox testing
â”œâ”€â”€ k8s/
â”‚   â”œâ”€â”€ values-shopops.yaml         # 5 microservices + DynamoDB cart integration
â”‚   â”œâ”€â”€ values-sandbox.yaml         # NodePort 30080 override for AWS ELB
â”‚   â”œâ”€â”€ hpa-ui.yaml                 # HorizontalPodAutoscaler (2..5 replicas @ 50% CPU)
â”‚   â”œâ”€â”€ monitoring-values.yaml      # kube-prometheus-stack persistent Helm values
â”‚   â”œâ”€â”€ prometheus-alert-rule.yaml  # PrometheusRule (ShopOpsPodCrashLooping, ShopOpsPodNotReady)
â”‚   â””â”€â”€ storageclass-gp3.yaml       # EBS gp3 StorageClass for EKS
â”œâ”€â”€ scripts/
â”‚   â”œâ”€â”€ setup-kubeconfig.sh         # Syncs kubeconfig to operator and Jenkins EC2
â”‚   â”œâ”€â”€ deploy-k8s.sh               # Helm deploy for retail + monitoring + alerts + HPA
â”‚   â”œâ”€â”€ load-test.sh                # Concurrent HTTP load test validating HPA scaling
â”‚   â””â”€â”€ cleanup.sh                  # Mandatory FinOps teardown + CLI verification
â””â”€â”€ docs/
    â”œâ”€â”€ ShopOps_Report.md / .pdf    # Comprehensive technical report with screenshots
    â”œâ”€â”€ post-mortem.md              # 1-page blameless post-mortem
    â”œâ”€â”€ grafana-dashboard.json      # Exported Grafana Kubernetes dashboard
    â””â”€â”€ screenshots/                # Real UI, Grafana, Prometheus, Jenkins, and CLI captures
```

---

## Quick Reproduction Guide

### 1. Provision AWS Infrastructure (Terraform)
```bash
cd terraform
terraform init
# For Sandbox testing:
terraform apply -var-file=sandbox.tfvars -auto-approve
# OR for AWS Academy Learner Lab (EKS + ECR):
terraform apply -var-file=eks.tfvars -auto-approve
```

### 2. Configure Kubernetes & Deploy Workloads
```bash
# In sandbox mode, fetch kubeconfig to ~/.kube/config and Jenkins EC2:
./scripts/setup-kubeconfig.sh

# Deploy retail microservices, kube-prometheus-stack, PrometheusRule, and HPA:
./scripts/deploy-k8s.sh sandbox   # or 'eks'
```

### 3. Verify Resilience & Serverless Remediation
```bash
# HPA Load Test (scales ui from 2 to 5 replicas)
./scripts/load-test.sh "$(cd terraform && terraform output -raw sandbox_ui_elb_url)" 60

# CloudWatch -> SNS -> Lambda -> DynamoDB & S3 Test
aws cloudwatch set-alarm-state --alarm-name shopops-worker-high-cpu --state-value ALARM --state-reason "Test alert"
aws s3 ls s3://shopops-incidents-$(aws sts get-caller-identity --query Account --output text)/incidents/ --recursive
```

### 4. Mandatory FinOps Cleanup
```bash
./scripts/cleanup.sh sandbox.tfvars   # or eks.tfvars
```

