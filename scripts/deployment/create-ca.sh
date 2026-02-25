#!/bin/bash
set -e

echo "Creating mTLS Certificate Authority"
echo "===================================="
echo ""

CA_DIR="./ca"
mkdir -p $CA_DIR

# Generate CA private key
openssl genrsa -out $CA_DIR/ca.key 4096

# Generate CA certificate
openssl req -new -x509 -key $CA_DIR/ca.key -out $CA_DIR/ca.crt -days 3650     -subj "/CN=MLOps Internal CA/O=MLOps Platform/C=US"

# Create Kubernetes secret
kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret tls mlops-ca-key-pair     --cert=$CA_DIR/ca.crt     --key=$CA_DIR/ca.key     -n cert-manager     --dry-run=client -o yaml | kubectl apply -f -

echo ""
echo "✓ CA certificate created and stored in Kubernetes"
echo "  Certificate: $CA_DIR/ca.crt"
echo "  Key: $CA_DIR/ca.key"
echo ""
echo "IMPORTANT: Backup ca.key securely and remove from disk!"
