#!/bin/bash
# scripts/setup-kubeconfig.sh — Fetch k3s kubeconfig to local machine and Jenkins EC2
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
SSH_KEY="${HOME}/.ssh/shopops-key"

cd "$PROJECT_ROOT/terraform"
MASTER_PUB=$(terraform output -raw k3s_master_public_ip)
MASTER_PRIV=$(terraform output -raw k3s_master_private_ip)
JENKINS_PUB=$(terraform output -raw jenkins_public_ip)
REGISTRY=$(terraform output -raw sandbox_registry_address)

echo "Waiting for k3s master ($MASTER_PUB) to finish bootstrap..."
for i in $(seq 1 40); do
  if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "$SSH_KEY" ec2-user@"$MASTER_PUB" "test -f /etc/rancher/k3s/k3s.yaml && /usr/local/bin/kubectl get nodes | grep -q 'k3s-worker.*Ready'" 2>/dev/null; then
    break
  fi
  echo "  [$i/40] Still waiting for k3s-master and k3s-worker to be Ready..."
  sleep 10
done

mkdir -p "${HOME}/.kube"
ssh -o StrictHostKeyChecking=no -i "$SSH_KEY" ec2-user@"$MASTER_PUB" "sudo cat /etc/rancher/k3s/k3s.yaml" \
  | sed "s/127.0.0.1/${MASTER_PUB}/g" > "${HOME}/.kube/shopops-sandbox.yaml"
chmod 600 "${HOME}/.kube/shopops-sandbox.yaml"
cp "${HOME}/.kube/shopops-sandbox.yaml" "${HOME}/.kube/config"

echo "Local kubectl configured:"
kubectl get nodes -o wide

# Push private-IP kubeconfig + registry endpoint onto Jenkins EC2
ssh -o StrictHostKeyChecking=no -i "$SSH_KEY" ec2-user@"$MASTER_PUB" "sudo cat /etc/rancher/k3s/k3s.yaml" \
  | sed "s/127.0.0.1/${MASTER_PRIV}/g" > /tmp/jenkins-kubeconfig.yaml

echo "Waiting for Jenkins EC2 ($JENKINS_PUB) SSH..."
for i in $(seq 1 30); do
  if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "$SSH_KEY" ec2-user@"$JENKINS_PUB" "sudo test -d /var/lib/jenkins/.kube" 2>/dev/null; then
    break
  fi
  sleep 10
done

scp -o StrictHostKeyChecking=no -i "$SSH_KEY" /tmp/jenkins-kubeconfig.yaml ec2-user@"$JENKINS_PUB":/tmp/kubeconfig
rm -f /tmp/jenkins-kubeconfig.yaml
ssh -o StrictHostKeyChecking=no -i "$SSH_KEY" ec2-user@"$JENKINS_PUB" "
  sudo mv /tmp/kubeconfig /var/lib/jenkins/.kube/config &&
  echo '${REGISTRY}' | sudo tee /var/lib/jenkins/.kube/sandbox_registry >/dev/null &&
  sudo chown -R jenkins:jenkins /var/lib/jenkins/.kube &&
  sudo chmod 600 /var/lib/jenkins/.kube/config
"
echo "Jenkins EC2 kubeconfig and sandbox_registry ($REGISTRY) configured!"
