#!/bin/bash
# scripts/load-test.sh — Generate HTTP load against Retail UI to verify HPA scaling (2 -> 5 pods)
set -euo pipefail

TARGET_URL="${1:?Usage: $0 <http://elb-or-ui-url>}"
DURATION_SEC="${2:-90}"

echo "Starting concurrent HTTP load test against $TARGET_URL for ${DURATION_SEC}s..."
kubectl delete pod shopops-loadgen -n retail --ignore-not-found=true

kubectl run shopops-loadgen -n retail --image=busybox:1.36 --restart=Never -- /bin/sh -c "
  end=\$(( \$(date +%s) + ${DURATION_SEC} ));
  for w in 1 2 3 4 5 6 7 8; do
    ( while [ \$(date +%s) -lt \$end ]; do wget -q -O- http://ui:80/home >/dev/null 2>&1 || true; done ) &
  done
  wait
"

echo "Monitoring HPA and UI pods..."
for i in $(seq 1 10); do
  echo "--- Sample $i ($(date +%H:%M:%S)) ---"
  kubectl get hpa -n retail
  kubectl get pods -n retail -l app.kubernetes.io/name=ui --no-headers | wc -l | xargs echo "UI Pod count:"
  sleep 10
done

kubectl delete pod shopops-loadgen -n retail --ignore-not-found=true
