# ShopOps: Automated Deployment of an E-Commerce Platform on AWS & Kubernetes

**Institution:** University of Constantine 2 — NTIC Faculty  
**Module:** DevOps & AWS Cloud  
**Supervisor:** Prof. Meriem Belguidoum  
**Team Members:**  
- **Anes Abdelmalek**  
- **Nazim Lebiad**  
- **Anis Guergouris**  

**Git Repository:** [`https://github.com/GIt-BITu/DevOps`](https://github.com/GIt-BITu/DevOps)  
**Upstream Reference:** [`https://github.com/aws-containers/retail-store-sample-app`](https://github.com/aws-containers/retail-store-sample-app)  
**Date:** December 6, 2026

---

## 1. General Description & Target Architecture

### 1.1 Project Overview
**ShopOps** automates the end-to-end provisioning, continuous integration, security scanning, Kubernetes deployment, observability, autoscaling, serverless incident remediation, and FinOps teardown of a cloud-native e-commerce platform based on the AWS Containers Retail Store Sample Application. The application comprises five loosely coupled microservices:
- **`ui` (Java / Spring Boot):** Server-rendered storefront UI exposed externally via AWS Load Balancer, communicating over HTTP with the four backend services.
- **`catalog` (Go):** Product catalog API backed by an in-cluster MySQL 8.0 database.
- **`carts` (Java / Spring Boot):** Shopping cart service connected directly to a managed **Amazon DynamoDB** table (`shopops-carts`) with a Global Secondary Index (`idx_global_customerId`).
- **`orders` (Java / Spring Boot):** Order management service backed by PostgreSQL 16.1 and asynchronous RabbitMQ 3 messaging.
- **`checkout` (Node.js / NestJS):** Checkout orchestration backed by Redis 6.0 and synchronous integration with `orders`.

### 1.2 Target Architecture Diagram
![ShopOps Target Architecture](screenshots/00_architecture_diagram.png)

### 1.3 Architectural Layers & Justification of Technical Choices

| Architectural Layer | Implemented Components | Technical Justification & AWS Academy Adaptation |
| :--- | :--- | :--- |
| **IaC & State** | Terraform `>= 1.9` with S3 remote backend (`shopops-tfstate-092942940327`) & dual-mode variables (`eks` / `sandbox`) | Guarantees reproducible creation and complete destruction (`terraform destroy`). Dual-mode IaC allowed full live validation on the free AWS Sandbox (EC2 k3s + VPC registry) before switching to `eks.tfvars` on the $50 Learner Lab (managed EKS v1.30 + ECR) without duplicating code. |
| **Network** | VPC `10.0.0.0/16`, 2 Public Subnets (`us-east-1a`, `us-east-1b`), Internet Gateway, **no NAT Gateway** | Eliminates the fixed `~$35/month` NAT Gateway charge while preserving multi-AZ high availability and AWS Load Balancer subnet discovery tags (`kubernetes.io/role/elb = 1`). |
| **Security & IAM** | Exclusive reuse of `LabRole` / `LabInstanceProfile`; restricted Security Groups (`105.111.10.32/32` + official GitHub Webhook CIDRs); IMDS `hop_limit = 2` | Zero static AWS access keys in Git or Jenkins. Setting `http_put_response_hop_limit = 2` enables Kubernetes Pods (2 network hops from host) to obtain temporary IAM credentials from EC2 IMDS to access DynamoDB `shopops-carts`. |
| **CI/CD** | GitHub Webhook → Jenkins EC2 (`t3.small`) → Docker Build → Trivy Scan → Registry Push → `kubectl set image` + `rollout status` | Automates every push to `master`. Trivy scans `HIGH,CRITICAL` OS and Java JAR CVEs prior to deployment. A 2 GB swapfile + EBS-backed `TMPDIR` prevents OOM/disk exhaustion on `t3.small`. |
| **Data (Hybrid)** | In-cluster MySQL, PostgreSQL, RabbitMQ, Redis + Managed On-Demand DynamoDB (`shopops-carts`) | Avoids expensive managed RDS/ElastiCache instances (`~$40–80/month`) while proving native AWS managed NoSQL integration (`PAY_PER_REQUEST`, zero idle cost). |
| **Observability & Serverless** | `kube-prometheus-stack` (Prometheus + Grafana + Alertmanager with persistent PVCs) + CloudWatch CPU Alarm → SNS → Python Lambda (`LabRole`) → DynamoDB (`shopops-incidents`) & S3 JSON Archive | Combines Kubernetes-level Pod/Node metrics and `PrometheusRule` alerts (`ShopOpsPodCrashLooping`) with AWS infrastructure monitoring and automated serverless incident auditing. |

---

## 2. Implementation Steps & Commented Screenshots

### Step 1 — Initialization, IAM Verification & Remote State
1. Cloned `aws-containers/retail-store-sample-app` into `/home/alan/Desktop/DevOps/Project` linked to `https://github.com/GIt-BITu/DevOps.git`.
2. Verified `LabRole` (`arn:aws:iam::092942940327:role/LabRole`) and its EC2 instance profile (`LabInstanceProfile`).
3. Audited Sandbox IAM boundaries (`VocLabPolicy1` / `VocLabPolicy2`): identified that `eks:CreateCluster`, `ecr:CreateRepository`, `budgets:ModifyBudget`, `gp3` volumes, and non-`amazon` AMIs are blocked in Sandbox mode, while EC2, VPC, ELB, S3, Lambda, SNS, CloudWatch, and `LabRole` DynamoDB access are permitted.
4. Provisioned S3 bucket `shopops-tfstate-092942940327` with versioning enabled for Terraform remote state.

### Step 2 — Terraform Foundation Deployment
Executed `terraform init && terraform apply -var-file=sandbox.tfvars -auto-approve` in `terraform/`:
- Created VPC `vpc-0425efef59e141226`, subnets `subnet-04520d019509d1b6e` and `subnet-00089db9287906369`, IGW, and restricted Security Groups.
- Provisioned 2-node Kubernetes (`k3s-master` at `98.82.9.170` / `10.0.1.103` and `k3s-worker` at `54.91.151.47` / `10.0.2.122`, `t3.medium`, AL2023) plus Jenkins EC2 (`100.59.15.210`, `t3.small`) and AWS ELB `shopops-ui-elb-1810995984.us-east-1.elb.amazonaws.com`.
- Provisioned DynamoDB tables `shopops-carts` (partition key `id`, GSI `idx_global_customerId`) and `shopops-incidents`, S3 archive bucket `shopops-incidents-092942940327`, SNS topic `shopops-alerts`, Python Lambda `shopops-incident-handler`, and CloudWatch alarm `shopops-worker-high-cpu`.

### Step 3 — Retail Store Microservices & DynamoDB Integration
Deployed the umbrella Helm chart (`src/app/chart`) via `scripts/deploy-k8s.sh sandbox` into namespace `retail` and verified all 10 initial Pods (`ui` x2, `catalog`, `catalog-mysql-0`, `carts`, `orders`, `orders-postgresql-0`, `orders-rabbitmq-0`, `checkout`, `checkout-redis`) reached `1/1 Running`.

![Retail Store Home via AWS ELB](screenshots/01_retail_store_home.png)
*Figure 1: Retail Store storefront served live through AWS Elastic Load Balancer (`http://shopops-ui-elb-1810995984.us-east-1.elb.amazonaws.com/home`), confirming end-to-end ingress routing from AWS ELB to `ui` pods on port `30080`.*

![Retail Store Cart persisted in DynamoDB](screenshots/02_retail_store_cart.png)
*Figure 2: Shopping cart (`/cart`) after adding product `Aqua Ace GT` (`$10000`). The `carts` microservice persisted this item directly to AWS DynamoDB table `shopops-carts` via `LabInstanceProfile` IMDS credentials without any static AWS keys.*

### Step 4 — Jenkins CI/CD Pipeline & GitHub Webhook
Registered GitHub Webhook ID `721523405` on `GIt-BITu/DevOps` targeting `http://100.59.15.210:8080/github-webhook/`. Pushing commit `18e17d3` delivered a `push` event (`HTTP 200 OK`) and automatically triggered Jenkins Build `#3` (`174s`, `SUCCESS`):
1. **Resolve Target Environment:** Detected Sandbox VPC registry (`10.0.1.103:30500/retail-ui:3`), or ECR in `eks` mode.
2. **Build Docker Image:** Compiled `src/ui` Java 21 Spring Boot application via multi-stage Dockerfile (`22.6s` Maven package).
3. **Trivy Security Scan:** Scanned `10.0.1.103:30500/retail-ui:3` for `HIGH,CRITICAL` CVEs using EBS-backed Trivy DB cache (`/var/lib/jenkins/.cache/trivy`).
4. **Push & Deploy:** Pushed image and executed `kubectl set image deployment/ui` + `kubectl rollout status deployment/ui -n retail`.

![Jenkins Pipeline Overview](screenshots/06_jenkins_pipeline.png)
*Figure 3: Jenkins `shopops-ui-pipeline` dashboard showing Build `#3` green (`SUCCESS`), alongside earlier diagnostic builds `#1` and `#2` documented in the post-mortem.*

![Jenkins Build #3 Console Trigger](screenshots/07_jenkins_build3_console.png)
*Figure 4: Jenkins Build `#3` console log confirming automatic execution via `Started by GitHub push by GIt-BITu` on commit `18e17d3`.*

![Jenkins Build #3 Rollout Success](screenshots/07b_jenkins_build3_deploy_success.png)
*Figure 5: Completion of Build `#3` showing `deployment "ui" successfully rolled out` across all 5 active `ui` replicas and `Finished: SUCCESS`.*

### Step 5 — Prometheus & Grafana Observability & Alerting
Installed `kube-prometheus-stack` in namespace `monitoring` with persistent volumes (`5Gi` for Grafana, `10Gi` for Prometheus), exported the Kubernetes pod resource dashboard to `docs/grafana-dashboard.json`, and deployed `PrometheusRule` `shopops-alerts`. To validate alerting, a deliberate `crashloop-test` pod was scheduled in `retail`, triggering `ShopOpsPodCrashLooping` (`rate(kube_pod_container_status_restarts_total{namespace="retail"}[5m]) > 0` for `30s`) into `FIRING` state.

![Prometheus ShopOpsPodCrashLooping Firing](screenshots/03_prometheus_alerts_firing.png)
*Figure 6: Prometheus `/alerts` UI filtered to `ShopOps`, showing `ShopOpsPodCrashLooping` and `ShopOpsPodNotReady` actively `FIRING` against `pod="crashloop-test"` in namespace `retail`.*

![Grafana Namespace Pods Dashboard](screenshots/04_grafana_k8s_pods.png)
*Figure 7: Grafana `Kubernetes / Compute Resources / Namespace (Pods)` dashboard displaying real-time CPU usage, CPU requests %, and memory consumption per microservice pod in `retail`.*

![Grafana Cluster Overview Dashboard](screenshots/05_grafana_cluster_overview.png)
*Figure 8: Grafana `Kubernetes / Compute Resources / Cluster` overview comparing resource utilization across `retail`, `monitoring`, and `kube-system` namespaces.*

### Step 6 — CloudWatch Alarm & Serverless Remediation
Triggered CloudWatch alarm `shopops-worker-high-cpu` (`CPUUtilization > 75%` on worker EC2 `i-0ad92ec288ac6f52f`) via `aws cloudwatch set-alarm-state`. SNS topic `shopops-alerts` immediately invoked `shopops-incident-handler` (Python 3.12 Lambda running under `LabRole`), which wrote the incident metadata into DynamoDB `shopops-incidents` and archived the full 1,676-byte CloudWatch JSON payload to S3 (`s3://shopops-incidents-092942940327/incidents/2026-12-06/5f7e67a8-02a0-4287-89a0-874bd1b6aea8.json`).

![Serverless CloudWatch, Lambda, DynamoDB and S3 Evidence](screenshots/09_serverless_dynamodb_s3.png)
*Figure 9: CLI verification of the serverless incident pipeline (S3 JSON archive + DynamoDB `shopops-incidents` record) alongside live `shopops-carts` DynamoDB persistence (`Aqua Ace GT`, `unitPrice: 10000`).*

### Step 7 — HPA Autoscaling, Rolling Rollback & FinOps Cleanup
1. Executed `./scripts/load-test.sh` (8 concurrent `wget` workers against `http://ui:80/home` for 60s): `ui-hpa` observed CPU climbing to `467%/50%` and scaled `ui` to **5 replicas**.
2. Executed `kubectl rollout undo deployment/ui -n retail` and verified zero-downtime rollback from `10.0.1.103:30500/retail-ui:3` to `public.ecr.aws/aws-containers/retail-store-sample-ui:1.6.3`, followed by rolling forward back to `:3`.
3. Executed `./scripts/cleanup.sh sandbox.tfvars` and verified complete teardown of EC2 instances, ELB, VPC, DynamoDB tables, Lambda, SNS, and incident S3 bucket via AWS CLI.

![HPA Scaling and Rolling Rollback Evidence](screenshots/08_hpa_and_rollback.png)
*Figure 10: Terminal output demonstrating HPA scaling `ui` from 4 to 5 pods at `467%/50%` CPU, zero-downtime `kubectl rollout undo`, and roll-forward to CI/CD image `:3`.*

![FinOps Cleanup Verified](screenshots/10_finops_cleanup_verified.png)
*Figure 11: Mandatory FinOps teardown executed via `scripts/cleanup.sh` and verified with AWS CLI (`0` running ShopOps EC2 instances, `0` ELBs, and `shopops-incidents` S3 bucket deleted).*

---

## 3. Source Code, Configuration Files & Scripts Explained

### 3.1 Infrastructure as Code (`terraform/`)
- **`terraform/versions.tf` & `terraform/backend.tf`:** Pins Terraform `>= 1.9.0` and AWS provider `~> 5.70`, applies default tags (`Project=shopops`, `ManagedBy=Terraform`), and configures encrypted remote state in S3 (`shopops-tfstate-092942940327`) with optional DynamoDB locking for Learner Lab.
- **`terraform/variables.tf`, `sandbox.tfvars`, `eks.tfvars`:** Parameterizes `deployment_mode` (`"eks"` or `"sandbox"`), operator IP CIDR (`105.111.10.32/32`), official GitHub Webhook IPv4 CIDRs, and Kubernetes version (`1.30`).
- **`terraform/main.tf`:**
  - Provisions the shared `10.0.0.0/16` VPC, two public subnets with `kubernetes.io/role/elb = "1"`, and Internet Gateway.
  - When `deployment_mode == "eks"`, creates `aws_ecr_repository.ui`, `aws_dynamodb_table.carts` (with `idx_global_customerId` GSI), `aws_dynamodb_table.incidents`, `aws_eks_cluster.shopops`, `aws_eks_node_group.workers` (2 x `t3.medium`, `LabRole`), and `aws_eks_addon.ebs_csi`.
  - When `deployment_mode == "sandbox"`, provisions `k3s-master` and `k3s-worker` (`t3.medium`, AL2023, `gp2` 30 GB, `http_put_response_hop_limit = 2`), `aws_elb.retail_ui`, and invokes `shopops-dynamodb-bootstrap` Lambda to manage DynamoDB tables under `LabRole`.
- **`terraform/jenkins.tf` & `terraform/scripts/jenkins_userdata.sh.tftpl`:** Provisions `t3.small` Jenkins EC2 with restricted SSH/8080 Security Group, 2 GB swapfile, 2 GB `/tmp` `tmpfs`, EBS-backed `java.io.tmpdir`, Docker, `kubectl`, `helm`, `trivy`, Java 21, Jenkins LTS, CI/CD plugins (`git`, `github`, `workflow-aggregator`, `ws-cleanup`), and Groovy job seeding (`shopops-ui-pipeline`).
- **`terraform/monitoring_serverless.tf`:** Creates S3 archive bucket (`force_destroy = true`), SNS topic `shopops-alerts`, `aws_lambda_function.incident_handler` (`LabRole`), SNS subscription, and `aws_cloudwatch_metric_alarm.high_cpu` (`> 75%` EC2 CPU).

### 3.2 Serverless Remediation (`lambda/`)
- **`lambda/incident_handler.py`:** Parses SNS-wrapped CloudWatch alarm JSON (`AlarmName`, `NewStateValue`, `NewStateReason`, `Region`), generates a UUID incident ID, inserts a structured record into DynamoDB `shopops-incidents`, and uploads the full JSON event to `s3://<bucket>/incidents/<YYYY-MM-DD>/<id>.json`.
- **`lambda/dynamodb_bootstrap.py`:** Sandbox helper invoked by Terraform `null_resource` under `LabRole` to create (and destroy on `terraform destroy`) `shopops-carts` (including GSI `idx_global_customerId`) and `shopops-incidents`.

### 3.3 CI/CD Pipeline (`Jenkinsfile`)
- **`Resolve Target Environment`:** Queries `aws sts get-caller-identity` and checks if ECR `retail-ui` exists; automatically targets ECR (`eks` mode) or the VPC registry `10.0.1.103:30500` (`sandbox` mode).
- **`Build Docker Image`:** Executes `docker build -t ${IMAGE_TAG} src/ui` (multi-stage Amazon Linux 2023 + Corretto Java 21 build).
- **`Trivy Security Scan`:** Runs `TMPDIR=/var/lib/jenkins/tmp trivy image --cache-dir /var/lib/jenkins/.cache/trivy --severity HIGH,CRITICAL --exit-code 0 ${IMAGE_TAG}` to surface vulnerabilities without stalling on upstream Java DB cache limits.
- **`Push Container Image` & `Deploy to Kubernetes`:** Authenticates to ECR (if `eks`) or pushes to VPC registry, updates `deployment/ui` via `kubectl set image`, verifies rollout via `kubectl rollout status --timeout=180s`, and cleans workspace in `post { always { cleanWs() } }`.

### 3.4 Kubernetes & Observability Manifests (`k8s/`)
- **`k8s/values-shopops.yaml` & `k8s/values-sandbox.yaml`:** Configures the 5 microservices with tuned CPU/memory requests for 2 x `t3.medium` nodes, disables local DynamoDB in favor of AWS `shopops-carts`, and exposes `ui` via `LoadBalancer` (`eks`) or `NodePort 30080` (`sandbox`).
- **`k8s/hpa-ui.yaml`:** Configures `HorizontalPodAutoscaler` (`minReplicas: 2`, `maxReplicas: 5`, `averageUtilization: 50%` CPU).
- **`k8s/monitoring-values.yaml` & `k8s/storageclass-gp3.yaml`:** Configures `kube-prometheus-stack` with persistent PVCs (`gp3` in EKS, `local-path` in Sandbox), `512Mi` memory limit for Grafana, and NodePort access (`30300`, `30900`, `30903`).
- **`k8s/prometheus-alert-rule.yaml`:** Defines `PrometheusRule` `shopops-alerts` with `ShopOpsPodCrashLooping` and `ShopOpsPodNotReady`.

### 3.5 Operational Scripts (`scripts/`)
- **`scripts/setup-kubeconfig.sh`:** Waits for `k3s-master` and `k3s-worker` readiness, configures `~/.kube/config`, and pushes private-IP kubeconfig + registry endpoint to `/var/lib/jenkins/.kube/`.
- **`scripts/deploy-k8s.sh`:** Updates Helm dependencies, deploys `retail`, renders unified manifest `dist/kubernetes.yaml`, installs `kube-prometheus-stack`, and applies `PrometheusRule` + `HPA`.
- **`scripts/load-test.sh`:** Runs 8 concurrent HTTP workers inside `retail` to stress `ui` and records HPA replica scaling.
- **`scripts/cleanup.sh`:** Deletes `retail` Services, uninstalls `monitoring` Helm release, deletes monitoring PVCs, runs `terraform destroy -auto-approve`, and verifies zero leftover billable resources via AWS CLI.
