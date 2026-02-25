# Build stage
FROM python:3.11-slim as builder
WORKDIR /app
COPY requirements.txt .
RUN pip install --user --no-cache-dir -r requirements.txt

# Runtime stage
FROM gcr.io/distroless/python3-debian11
ENV PATH=/root/.local/bin:$PATH
COPY --from=builder /root/.local /root/.local
WORKDIR /app

# TLS root CAs for in-cluster HTTPS endpoints (if any).
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY libs/common /app/libs/common
COPY workers/run-orchestrator /app/workers/run-orchestrator
RUN pip install --no-cache-dir -r /app/workers/run-orchestrator/requirements.txt

WORKDIR /app/workers/run-orchestrator
CMD ["python","main.py"]
