# kind (demo)

This environment is for **CPU-only demos** on a laptop/desktop.


## Requirements
- Docker
- kind
- kubectl
- helm v3

## Quickstart

```bash
bash ./scripts/kind/up.sh
```

## Access

### Direct (NodePort)

The `control-plane-api` Service is exposed as NodePort `30080` in KIND.

```bash
curl \
  -H "X-Tenant-Id: 11111111-1111-1111-1111-111111111111" \
  -H "X-Project-Id: 00000000-0000-0000-0000-000000000001" \
  -H "X-User-Id: demo" \
  http://localhost:30080/api/v1/overview
```

### Via API Gateway (Envoy Gateway)

1) In one terminal:

```bash
bash ./scripts/kind/port-forward-gateway.sh
```

2) In another terminal:

```bash
curl -H "Host: tenant-a.mlops.local" -H "X-User-Id: demo" http://localhost:30081/api/v1/overview
```

## Tenants

Tenant namespaces and isolation policies are generated from:
- `deploy/tenants/tenants.yaml`

Run:

```bash
python scripts/generate_tenant_manifests.py
```

Generated outputs:
- `deploy/k8s/networking/tenants/generated/tenants.generated.yaml`
- `deploy/k8s/api-gateway/generated/tenant-httproutes.generated.yaml`
