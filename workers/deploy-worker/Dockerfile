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
COPY libs/common /app/libs/common
COPY workers/deploy-worker /app/workers/deploy-worker
RUN pip install --no-cache-dir -r /app/workers/deploy-worker/requirements.txt
WORKDIR /app/workers/deploy-worker
CMD ["python","main.py"]
