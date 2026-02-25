#!/bin/bash
set -e

echo "MLOps Platform Pre-Flight Checks"
echo "================================="
echo ""

# Check kubectl
echo "✓ Checking kubectl..."
kubectl version --client || {
    echo "ERROR: kubectl not found"
    exit 1
}

# Check cluster access
echo "✓ Checking cluster access..."
kubectl cluster-info || {
    echo "ERROR: Cannot access cluster"
    exit 1
}

# Check required namespaces
echo "✓ Checking namespaces..."
for ns in mlops-system cert-manager external-secrets-system; do
    kubectl get namespace $ns 2>/dev/null || {
        echo "WARN: Namespace $ns does not exist (will be created)"
    }
done

# Check for cert-manager
echo "✓ Checking cert-manager..."
kubectl get crd certificates.cert-manager.io 2>/dev/null || {
    echo "WARN: cert-manager CRDs not found"
    echo "  Install with: kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml"
}

# Check for External Secrets
echo "✓ Checking External Secrets Operator..."
kubectl get crd externalsecrets.external-secrets.io 2>/dev/null || {
    echo "WARN: External Secrets CRDs not found"
    echo "  Install with: kubectl apply -f https://raw.githubusercontent.com/external-secrets/external-secrets/main/deploy/crds/bundle.yaml"
}

# Check for Kyverno
echo "✓ Checking Kyverno..."
kubectl get crd clusterpolicies.kyverno.io 2>/dev/null || {
    echo "WARN: Kyverno CRDs not found"
    echo "  Install with: kubectl apply -f https://github.com/kyverno/kyverno/releases/latest/download/install.yaml"
}

# Check AWS credentials (if using AWS)
echo "✓ Checking AWS credentials..."
aws sts get-caller-identity 2>/dev/null || {
    echo "WARN: AWS credentials not configured (skip if not using AWS)"
}

echo ""
echo "Pre-flight checks complete!"
echo ""
echo "Next steps:"
echo "1. Create secrets in AWS Secrets Manager (see docs/ENVIRONMENT_VARIABLES.md)"
echo "2. Generate CA certificate (./scripts/deployment/create-ca.sh)"
echo "3. Deploy platform (./scripts/deployment/deploy.sh)"
