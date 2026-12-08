#!/bin/bash
# scripts/cleanup.sh — Mandatory FinOps cleanup protocol before closing AWS Learner Lab / Sandbox session
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
TFVARS_FILE="${1:-sandbox.tfvars}"

echo "=== [1/5] Deleting Kubernetes LoadBalancer/Services in 'retail' namespace ==="
kubectl delete svc --all -n retail --ignore-not-found=true || true

echo "=== [2/5] Uninstalling kube-prometheus-stack Helm release in 'monitoring' ==="
helm uninstall monitoring -n monitoring || true

echo "=== [3/5] Deleting PersistentVolumeClaims in 'monitoring' namespace ==="
kubectl delete pvc --all -n monitoring --ignore-not-found=true || true

echo "=== [4/5] Running Terraform Destroy ($TFVARS_FILE) ==="
cd "$PROJECT_ROOT/terraform"
terraform destroy -var-file="$TFVARS_FILE" -auto-approve

echo "=== [5/5] CLI Verification of Cleanup ==="
aws ec2 describe-instances --filters "Name=tag:Project,Values=shopops" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'Reservations[*].Instances[*].[InstanceId,State.Name]' --output table
aws elb describe-load-balancers --query 'LoadBalancerDescriptions[?starts_with(LoadBalancerName, `shopops`)].LoadBalancerName' --output text || true
aws s3 ls | grep shopops-incidents || echo "No shopops-incidents bucket remaining."
echo "=== FinOps Cleanup Complete ==="
