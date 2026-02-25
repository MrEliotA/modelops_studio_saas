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
COPY services/llm-embeddings-service /app/services/llm-embeddings-service
RUN pip install --no-cache-dir -r /app/services/llm-embeddings-service/requirements.txt
WORKDIR /app/services/llm-embeddings-service
EXPOSE 8000
CMD ["uvicorn","app.main:app","--host","0.0.0.0","--port","8000"]
