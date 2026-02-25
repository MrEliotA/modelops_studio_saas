#!/bin/bash
set -e

echo "MLOps Platform Post-Deployment Validation"
echo "=========================================="
echo ""

FAILED=0

# Check pods
echo "Checking pod status..."
PENDING=$(kubectl get pods -n mlops-system --field-selector=status.phase!=Running,status.phase!=Succeeded -o name 2>/dev/null | wc -l)
if [ "$PENDING" -gt 0 ]; then
    echo "WARN: $PENDING pods not running"
    kubectl get pods -n mlops-system --field-selector=status.phase!=Running,status.phase!=Succeeded
    FAILED=1
else
    echo "✓ All pods running"
fi

# Check HPAs
echo "Checking HPAs..."
HPA_COUNT=$(kubectl get hpa -n mlops-system -o name 2>/dev/null | wc -l)
if [ "$HPA_COUNT" -lt 5 ]; then
    echo "WARN: Expected 5 HPAs, found $HPA_COUNT"
    FAILED=1
else
    echo "✓ HPAs configured ($HPA_COUNT)"
fi

# Check PDBs
echo "Checking PDBs..."
PDB_COUNT=$(kubectl get pdb -n mlops-system -o name 2>/dev/null | wc -l)
if [ "$PDB_COUNT" -lt 8 ]; then
    echo "WARN: Expected 8 PDBs, found $PDB_COUNT"
    FAILED=1
else
    echo "✓ PDBs configured ($PDB_COUNT)"
fi

# Check External Secrets
echo "Checking External Secrets..."
SYNCED=$(kubectl get externalsecret -n mlops-system -o jsonpath='{.items[?(@.status.conditions[0].type=="Ready")].status.conditions[0].status}' 2>/dev/null | grep -c "True" || echo "0")
TOTAL=$(kubectl get externalsecret -n mlops-system -o name 2>/dev/null | wc -l)
if [ "$SYNCED" -ne "$TOTAL" ]; then
    echo "WARN: $SYNCED/$TOTAL secrets synced"
    FAILED=1
else
    echo "✓ External Secrets synced ($SYNCED/$TOTAL)"
fi

# Check mTLS certificates
echo "Checking mTLS certificates..."
READY=$(kubectl get certificate -n mlops-system -o jsonpath='{.items[?(@.status.conditions[0].type=="Ready")].status.conditions[0].status}' 2>/dev/null | grep -c "True" || echo "0")
TOTAL_CERTS=$(kubectl get certificate -n mlops-system -o name 2>/dev/null | wc -l)
if [ "$READY" -ne "$TOTAL_CERTS" ]; then
    echo "WARN: $READY/$TOTAL_CERTS certificates ready"
    FAILED=1
else
    echo "✓ mTLS certificates ready ($READY/$TOTAL_CERTS)"
fi

# Test health endpoint
echo "Testing API health..."
GATEWAY_POD=$(kubectl get pod -n api-gateway -l app.kubernetes.io/name=envoy-gateway -o name 2>/dev/null | head -1)
if [ -n "$GATEWAY_POD" ]; then
    kubectl exec -n api-gateway $GATEWAY_POD -- curl -s -H "Host: tenant-a.mlops.local" http://localhost/api/v1/health > /dev/null 2>&1
    if [ $? -eq 0 ]; then
        echo "✓ API health endpoint accessible"
    else
        echo "WARN: API health endpoint not accessible"
        FAILED=1
    fi
else
    echo "WARN: Gateway pod not found"
    FAILED=1
fi

echo ""
if [ $FAILED -eq 0 ]; then
    echo "✅ All validations passed!"
    exit 0
else
    echo "⚠️ Some validations failed - review warnings above"
    exit 1
fi
