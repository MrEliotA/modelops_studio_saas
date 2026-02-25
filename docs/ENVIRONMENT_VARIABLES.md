# Environment Variables Reference

## Required Variables

### Database Configuration
- `POSTGRES_HOST` - PostgreSQL host (default: `localhost`)
- `POSTGRES_PORT` - PostgreSQL port (default: `5432`)
- `POSTGRES_USER` - PostgreSQL username
- `POSTGRES_PASSWORD` - PostgreSQL password (use External Secrets in production)
- `POSTGRES_DB` - PostgreSQL database name (default: `mlops`)

### NATS Configuration
- `NATS_URL` - NATS server URL (default: `nats://localhost:4222`)
- `NATS_USER` - NATS username (optional)
- `NATS_PASSWORD` - NATS password (optional, use External Secrets in production)

### S3 Configuration
- `S3_ENDPOINT` - S3 endpoint URL (e.g., `https://s3.us-west-2.amazonaws.com`)
- `S3_BUCKET` - S3 bucket name for artifacts
- `AWS_ACCESS_KEY_ID` - AWS access key (use IRSA in production)
- `AWS_SECRET_ACCESS_KEY` - AWS secret key (use IRSA in production)
- `AWS_REGION` - AWS region (default: `us-west-2`)

### MLflow Configuration
- `MLFLOW_TRACKING_URI` - MLflow tracking server URI
- `MLFLOW_S3_ENDPOINT_URL` - S3 endpoint for MLflow artifacts

### Kubeflow Pipelines Configuration
- `KFP_API_URL` - Kubeflow Pipelines API URL (default: `http://ml-pipeline:8888`)

### KServe Configuration
- `KSERVE_INGRESS_DOMAIN` - Domain for KServe inference services

### Authentication & Tenancy
- `AUTH_MODE` - Authentication mode (`passthrough` or `jwt`, default: `passthrough`)
- `TENANCY_SKIP_PATHS` - Comma-separated paths to skip tenancy (default: `/health,/healthz,/metrics`)

### Observability
- `OTEL_EXPORTER_OTLP_ENDPOINT` - OpenTelemetry collector endpoint
- `LOG_LEVEL` - Logging level (default: `INFO`)
- `STRUCTURED_LOGGING` - Enable structured logging (default: `true`)

## Optional Variables

### Feature Flags
- `ENABLE_GPU_SCHEDULER` - Enable GPU scheduler (default: `true`)
- `ENABLE_METERING` - Enable usage metering (default: `true`)
- `ENABLE_LLM_SERVICES` - Enable LLM services (default: `false`)

### Performance
- `WORKER_CONCURRENCY` - Number of concurrent worker tasks (default: `10`)
- `API_RATE_LIMIT` - API rate limit per minute (default: `100`)

### Development
- `DEBUG` - Enable debug mode (default: `false`)
- `RELOAD` - Enable auto-reload (dev only, default: `false`)

## Service-Specific Variables

### GPU Jobs Service
- `GPU_JOB_TTL_SECONDS` - Time to keep completed jobs (default: `3600`)
- `GPU_JOB_CLEANUP_INTERVAL` - Cleanup interval in seconds (default: `900`)

### Metering Service
- `METERING_FLUSH_INTERVAL` - Metrics flush interval (default: `60`)

### LLM Services
- `OPENAI_API_KEY` - OpenAI API key (if using OpenAI)
- `ANTHROPIC_API_KEY` - Anthropic API key (if using Claude)
- `HF_API_KEY` - Hugging Face API key (if using HF models)

## Production Deployment

In production, use:
1. **External Secrets Operator** for sensitive values (DB passwords, API keys)
2. **IRSA** (IAM Roles for Service Accounts) for AWS credentials
3. **ConfigMaps** for non-sensitive configuration
4. **Environment-specific overlays** with Kustomize

Example External Secret:
```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: mlops-secrets
spec:
  secretStoreRef:
    name: aws-secrets-manager
  target:
    name: mlops-secrets
  data:
    - secretKey: POSTGRES_PASSWORD
      remoteRef:
        key: mlops/postgres/credentials
        property: password
```

See `HARDENING_GUIDE.md` for complete deployment instructions.
