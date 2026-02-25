# control-plane-api

Main BFF (Backend-for-Frontend) API for multi-tenant MLOps operations

## Overview

This service is part of the MLOps Platform v2.2.0 and provides main bff (backend-for-frontend) api for multi-tenant mlops operations.

## API Endpoints

See `openapi/control-plane-api.openapi.yaml` for complete API specification.

### Health Endpoints

- `GET /health` - Health check (no auth required)
- `GET /api/v1/health` - Health check with version (no auth required)

### Main Endpoints

(Service-specific endpoints documented in OpenAPI spec)

## Environment Variables

See `docs/ENVIRONMENT_VARIABLES.md` for complete list.

### Required

- `POSTGRES_HOST` - Database host
- `POSTGRES_PORT` - Database port
- `POSTGRES_USER` - Database username
- `POSTGRES_PASSWORD` - Database password
- `POSTGRES_DB` - Database name
- `NATS_URL` - NATS server URL

### Optional

- `LOG_LEVEL` - Logging level (default: INFO)
- `DEBUG` - Debug mode (default: false)

## Development

### Local Development

```bash
# Install dependencies
cd services/control-plane-api
pip install -r requirements.txt

# Run locally
export POSTGRES_HOST=localhost
export NATS_URL=nats://localhost:4222
python app/main.py
```

### Testing

```bash
# Run tests
pytest tests/
```

### Building

```bash
# Build Docker image
docker build -t control-plane-api:dev .

# Run container
docker run -p 8000:8000   -e POSTGRES_HOST=localhost   -e NATS_URL=nats://host.docker.internal:4222   control-plane-api:dev
```

## Deployment

Deployed via Kustomize:

```bash
kubectl apply -k deploy/k8s/mlops-saas/base/services/
```

See `HARDENING_GUIDE.md` for production deployment instructions.

## Architecture

This service:
- Uses FastAPI for REST API
- Connects to PostgreSQL for persistence
- Uses NATS JetStream for async messaging
- Implements multi-tenancy via headers
- Provides OpenTelemetry tracing

## Security

- Runs as non-root user (UID 10000)
- Uses distroless base image
- Read-only root filesystem
- All capabilities dropped
- Enforces Pod Security Standards

## Monitoring

Metrics exposed at `/metrics` (Prometheus format):
- Request latency
- Request count
- Error rate
- Database connection pool stats
- NATS connection stats

## Related Services

- See `README.md` in project root for platform overview
- See `docs/ARCHITECTURE.md` for architecture details
- See `HARDENING_GUIDE.md` for security details
