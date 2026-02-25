# MLOps SaaS Platform - v2.1.0 (Hardened Release)

A production-ready, GitOps-friendly **multi-tenant MLOps control-plane** that runs on a shared Kubernetes cluster with enterprise-grade security and reliability.

## Platform Capabilities

This platform combines modern open-source tools for:
- Multi-tenant MLOps APIs (projects, templates, runs, models, deployments)
- Async workers (NATS JetStream) for orchestration
- Kubeflow Pipelines (KFP) as the orchestration backend
- KServe for model serving (including Triton runtime)

> This is an MVP. Latency, cost-optimization, and enterprise-grade controls can be layered in later.

---

## High-level architecture

```mermaid
graph TD
  UI["Internal Panel / UI"] -->|HTTPS| EDGE["API Gateway (Envoy Gateway) / Edge"]
  EDGE -->|tenant-aware routing| BFF["control-plane-api (BFF)"]

  BFF --> DB[(Postgres)]
  BFF --> NATS[(NATS JetStream)]

  subgraph Workers
    RO[run-orchestrator]
    TW[training-worker]
    DW[deployment-worker]
  end

  NATS --> RO
  NATS --> TW
  NATS --> DW

  %% Orchestration backend
  RO -->|PIPELINE_BACKEND=kfp| KFP[Kubeflow Pipelines API]

  %% Serving
  DW --> KS[KServe]
  KS --> IS[InferenceService]
  IS --> GPU[GPU Nodes]

  %% Registry
  BFF --> REG[registry-service]
  REG --> OBJ[(S3-compatible Artifact Store)]

  %% Templates
  BFF --> TPL["template-service (catalog)"]
```

### Edge / Auth options

- **Demo / kind**: either
  - Direct NodePort (30080) to control-plane-api + Host header (tenant-a.mlops.local)
  - Or via Envoy Gateway (port-forward to :30081) + Host header
- **Production**: Envoy Gateway is the default edge entrypoint in this repo. Your internal panel can still handle AuthN/AuthZ and forward identity headers to the BFF.

---

## Documentation

- Architecture: `docs/ARCHITECTURE.md`
- Environments: `docs/ENVIRONMENTS.md`
- Serving (KServe/Triton/Rollout): `docs/SERVING.md`
- SageMaker comparison: `docs/SAGEMAKER_COMPARISON.md`

## Multi-tenancy headers

All APIs expect these headers:

- `X-Tenant-Id`
- `X-Project-Id`
- `X-User-Id`
- `X-Roles` (optional, comma or whitespace separated)

### Demo vs production

- `AUTH_MODE=passthrough` is intended for **demo**: it trusts `X-User-Id`/`X-Roles`.
- In production, only use passthrough if the control-plane is reachable **only** through a trusted edge.
- Planned upgrades:
  - JWT verification mode (`AUTH_MODE=jwt`)
  - Policy-based authorization (OPA/Kyverno integration)

---

## Templates (YAML-only, allowlisted)

Templates are stored as **catalog entries** and executed as **pipeline YAML packages**.

Key properties:
- No `git clone` for user-provided repos in the cluster
- No pipeline compilation step during execution
- `run-orchestrator` fetches the pipeline YAML from template-service:
  - `GET /api/v1/templates/{template_id}/package`

See:
- `services/template-service/catalog/`
- `workers/run-orchestrator/`

---

## Local dev (docker compose)

```bash
make up
```

Endpoints:
- Control plane: http://localhost:8000
- NATS: http://localhost:8222
- Postgres: localhost:5432

---

## Kind demo

```bash
bash ./scripts/kind/up.sh
```

Demo (direct NodePort — explicit tenant headers):
```bash
curl \
  -H "X-Tenant-Id: 11111111-1111-1111-1111-111111111111" \
  -H "X-Project-Id: 00000000-0000-0000-0000-000000000001" \
  -H "X-User-Id: demo" \
  http://localhost:30080/api/v1/overview
```

Demo (via API gateway — tenant headers injected from Host):
```bash
# terminal 1
bash ./scripts/kind/port-forward-gateway.sh

# terminal 2
curl -H "Host: tenant-a.mlops.local" -H "X-User-Id: demo" http://localhost:30081/api/v1/overview
```

---

## Production GitOps (ArgoCD) - v2.1.0 Hardened Deployment

### Quick Start (Hardened Production)

**Prerequisites:**
- Kubernetes 1.28+
- kubectl configured
- Helm 3.x installed
- AWS account (for Secrets Manager, S3)

**Step 1: Install Core Infrastructure**

```bash
# Install cert-manager
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml

# Install External Secrets Operator
kubectl apply -f https://raw.githubusercontent.com/external-secrets/external-secrets/main/deploy/crds/bundle.yaml
kubectl apply -f https://raw.githubusercontent.com/external-secrets/external-secrets/main/deploy/external-secrets.yaml

# Install Kyverno
kubectl apply -f https://github.com/kyverno/kyverno/releases/latest/download/install.yaml

# Install metrics-server (for HPA)
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

**Step 2: Deploy Security Components**

```bash
# Create CA for mTLS
./scripts/create-ca.sh

# Deploy External Secrets
kubectl apply -k deploy/k8s/security/external-secrets/

# Deploy mTLS certificates
kubectl apply -k deploy/k8s/security/mtls/

# Deploy Kyverno policies
kubectl apply -k deploy/k8s/policies/kyverno/
```

**Step 3: Deploy MLOps Platform**

```bash
# Deploy base platform
kubectl apply -k deploy/k8s/mlops-saas/base/

# Deploy PDBs, HPAs, Cluster Autoscaler
kubectl apply -k deploy/k8s/mlops-saas/base/pdbs/
kubectl apply -k deploy/k8s/mlops-saas/base/hpas/
kubectl apply -k deploy/k8s/autoscaling/cluster-autoscaler/
```

**Step 4: Deploy Observability**

```bash
# Deploy Prometheus & Grafana
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install prometheus prometheus-community/kube-prometheus-stack -n mlops-system

# Deploy Loki, Tempo, GPU metrics, alerts
kubectl apply -f deploy/k8s/observability/loki/loki.yaml
kubectl apply -f deploy/k8s/observability/tempo/tempo.yaml
kubectl apply -f deploy/k8s/observability/gpu-metrics/dcgm-exporter.yaml
kubectl apply -f deploy/k8s/observability/alerts/prometheus-rules.yaml
```

**Verification:**

```bash
# Check all pods are running
kubectl get pods -n mlops-system

# Check HPAs
kubectl get hpa -n mlops-system

# Check PDBs
kubectl get pdb -n mlops-system

# Check secrets are synced
kubectl get externalsecret -n mlops-system

# Test API
curl -H "Host: tenant-a.mlops.local" https://api.example.com/api/v1/health
```

📋 **See [HARDENING_GUIDE.md](HARDENING_GUIDE.md) for detailed deployment and migration instructions.**

---

### Traditional ArgoCD Deployment

1) Apply:
- `deploy/argocd/app-of-apps-prod.yaml`

2) ArgoCD syncs everything under:
- `deploy/argocd/apps-prod/`

Included apps (baseline):
- `mlops-saas` (platform)
- `monitoring` + dashboards
- `kubeflow-pipelines`
- `kserve`
- `gpu-operator`
- `networking` (tenant namespaces + NetworkPolicy)
- `envoy-gateway-crds` + `envoy-gateway` (Gateway API controller)
- `api-gateway` (tenant-aware HTTPRoutes)

---

## Health endpoints

To keep Kubernetes liveness/readiness probes working without tenancy headers, tenancy is skipped for:
- `/api/v1/healthz`
- `/healthz`
- `/metrics`

Override via:
- `TENANCY_SKIP_PATHS` (comma separated, supports `*` suffix for prefixes)

---



---

## Troubleshooting

### Common Issues

**Pods stuck in `CrashLoopBackOff`:**
```bash
# Check pod logs
kubectl logs -n mlops-system <pod-name>

# Check events
kubectl describe pod -n mlops-system <pod-name>

# Common causes:
# 1. Missing environment variables (check External Secrets)
# 2. Database connection issues (verify Postgres is accessible)
# 3. NATS connection issues (verify NATS is running)
```

**External Secrets not syncing:**
```bash
# Check External Secret status
kubectl describe externalsecret -n mlops-system <secret-name>

# Verify AWS credentials
kubectl logs -n external-secrets-system deployment/external-secrets

# Common causes:
# 1. IAM role not configured correctly
# 2. Secret doesn't exist in AWS Secrets Manager
# 3. Secret name mismatch
```

**HPAs not scaling:**
```bash
# Check HPA status
kubectl describe hpa -n mlops-system <hpa-name>

# Check metrics-server
kubectl get apiservice v1beta1.metrics.k8s.io

# Common causes:
# 1. metrics-server not installed
# 2. Resource requests not set on pods
# 3. Current usage below threshold
```

**mTLS certificate errors:**
```bash
# Check certificate status
kubectl describe certificate -n mlops-system <cert-name>

# Check cert-manager logs
kubectl logs -n cert-manager deployment/cert-manager

# Common causes:
# 1. CA secret not created
# 2. ClusterIssuer not configured
# 3. Certificate DNS names incorrect
```

**Rate limiting issues:**
```bash
# Check if rate limit is triggered
# Response will be 429 Too Many Requests

# Adjust rate limit
kubectl edit backendtrafficpolicy -n mlops-system rate-limit-policy

# Monitor rate limit metrics
kubectl logs -n api-gateway <gateway-pod>
```

### Debugging Tips

**View all resources in namespace:**
```bash
kubectl get all -n mlops-system
```

**Check resource usage:**
```bash
kubectl top pods -n mlops-system
kubectl top nodes
```

**View events:**
```bash
kubectl get events -n mlops-system --sort-by='.lastTimestamp'
```

**Exec into pod for debugging:**
```bash
kubectl exec -it -n mlops-system <pod-name> -- /bin/sh
```

**Port-forward for local testing:**
```bash
# Forward control-plane-api
kubectl port-forward -n mlops-system svc/control-plane-api 8000:8000

# Test
curl -H "X-Tenant-Id: tenant-a" http://localhost:8000/api/v1/health
```

### Getting Help

- **Documentation:** See `docs/` directory
- **Deployment Guide:** `HARDENING_GUIDE.md`
- **Environment Variables:** `docs/ENVIRONMENT_VARIABLES.md`
- **Testing:** `tests/` directory
- **Scripts:** `scripts/deployment/` directory

---

## License

Internal / private.
