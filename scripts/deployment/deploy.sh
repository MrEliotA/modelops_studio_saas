#!/bin/bash
set -e

echo "MLOps Platform Deployment"
echo "========================="
echo ""

# Phase 1: Infrastructure
echo "Phase 1: Deploying Infrastructure Components..."
kubectl apply -k deploy/k8s/security/external-secrets/ || echo "WARN: External Secrets failed"
kubectl apply -k deploy/k8s/security/mtls/ || echo "WARN: mTLS certificates failed"
kubectl apply -k deploy/k8s/policies/kyverno/ || echo "WARN: Kyverno policies failed"

# Wait for secrets to sync
echo "Waiting for secrets to sync (30s)..."
sleep 30

# Phase 2: Platform
echo "Phase 2: Deploying Platform..."
kubectl apply -k deploy/k8s/mlops-saas/base/

# Phase 3: Reliability
echo "Phase 3: Deploying Reliability Components..."
kubectl apply -k deploy/k8s/mlops-saas/base/pdbs/
kubectl apply -k deploy/k8s/mlops-saas/base/hpas/
kubectl apply -k deploy/k8s/autoscaling/cluster-autoscaler/ || echo "WARN: Cluster autoscaler failed"

# Phase 4: Observability
echo "Phase 4: Deploying Observability Stack..."
kubectl apply -f deploy/k8s/observability/loki/loki.yaml || echo "WARN: Loki failed"
kubectl apply -f deploy/k8s/observability/tempo/tempo.yaml || echo "WARN: Tempo failed"
kubectl apply -f deploy/k8s/observability/gpu-metrics/dcgm-exporter.yaml || echo "WARN: GPU metrics failed"
kubectl apply -f deploy/k8s/observability/alerts/prometheus-rules.yaml || echo "WARN: Prometheus rules failed"

echo ""
echo "Deployment complete!"
echo ""
echo "Verify with:"
echo "  kubectl get pods -n mlops-system"
echo "  kubectl get hpa -n mlops-system"
echo "  kubectl get pdb -n mlops-system"
