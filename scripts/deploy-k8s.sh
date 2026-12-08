#!/bin/bash
# scripts/deploy-k8s.sh — Deploy Retail Store Microservices, Prometheus/Grafana, Alerts, and HPA
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
MODE="${1:-sandbox}"

cd "$PROJECT_ROOT"

echo "=== [1/5] Updating umbrella Helm chart dependencies ==="
helm dependency update src/app/chart

echo "=== [2/5] Deploying 5 Retail Store Microservices in 'retail' namespace ==="
kubectl create namespace retail --dry-run=client -o yaml | kubectl apply -f -
if [ "$MODE" = "sandbox" ]; then
  helm upgrade --install retail ./src/app/chart \
    --namespace retail \
    -f k8s/values-shopops.yaml \
    -f k8s/values-sandbox.yaml \
    --wait --timeout 8m
else
  kubectl apply -f k8s/storageclass-gp3.yaml
  helm upgrade --install retail ./src/app/chart \
    --namespace retail \
    -f k8s/values-shopops.yaml \
    --wait --timeout 8m
fi

echo "=== [3/5] Generating unified Kubernetes manifest dist/kubernetes.yaml ==="
mkdir -p dist
if [ "$MODE" = "sandbox" ]; then
  helm template retail ./src/app/chart --namespace retail -f k8s/values-shopops.yaml -f k8s/values-sandbox.yaml > dist/kubernetes.yaml
else
  helm template retail ./src/app/chart --namespace retail -f k8s/values-shopops.yaml > dist/kubernetes.yaml
fi

echo "=== [4/5] Installing kube-prometheus-stack in 'monitoring' namespace ==="
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
helm repo update
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -

if [ "$MODE" = "sandbox" ]; then
  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
    --namespace monitoring \
    -f k8s/monitoring-values.yaml \
    --set grafana.persistence.storageClassName=local-path \
    --set prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.storageClassName=local-path \
    --wait --timeout 8m
else
  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
    --namespace monitoring \
    -f k8s/monitoring-values.yaml \
    --wait --timeout 8m
fi

echo "=== [5/5] Applying PrometheusRule alerts and UI HorizontalPodAutoscaler ==="
kubectl apply -f k8s/prometheus-alert-rule.yaml
kubectl apply -f k8s/hpa-ui.yaml

echo "=== Deployment Complete ==="
kubectl get pods -n retail
kubectl get pods -n monitoring
kubectl get hpa -n retail
