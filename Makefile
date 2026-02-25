.PHONY: help
.DEFAULT_GOAL := help

# Prefer Docker Compose v2 plugin (`docker compose`).
# You can override: `make DOCKER_COMPOSE=docker-compose up`
DOCKER_COMPOSE ?= docker compose

# Keep kind cluster naming consistent with scripts/kind/*.sh
KIND_CLUSTER_NAME ?= mlops

##@ General

help: ## Display this help
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Development

.PHONY: up
up: ## Start local environment (Docker Compose) + bootstrap (migrations, buckets, NATS streams)
	$(DOCKER_COMPOSE) up -d --build
	bash ./scripts/dev-bootstrap.sh
	@echo "✓ Development environment started"
	@echo "  Control Plane API: http://localhost:8000"
	@echo "  NATS: http://localhost:8222"
	@echo "  Postgres: localhost:5432"
	@echo "  MinIO: http://localhost:9001 (console)"
	@echo ""
	@echo "Next: run the happy path demo"
	@echo "  ./examples/happy-path/e2e.sh"

.PHONY: dev-up
dev-up: up ## Alias for `make up`

.PHONY: down
down: ## Stop local Docker Compose environment
	$(DOCKER_COMPOSE) down
	@echo "✓ Development environment stopped"

.PHONY: dev-down
dev-down: down ## Alias for `make down`

.PHONY: logs
logs: ## Tail Docker Compose logs
	$(DOCKER_COMPOSE) logs -f

.PHONY: dev-logs
dev-logs: logs ## Alias for `make logs`

.PHONY: clean-volumes
clean-volumes: ## Stop Docker Compose + remove volumes
	$(DOCKER_COMPOSE) down -v
	@echo "✓ Development environment cleaned"

.PHONY: dev-clean
dev-clean: clean-volumes ## Alias for `make clean-volumes`

##@ Testing

.PHONY: test
test: ## Run all tests
	pytest tests/ -v

.PHONY: test-coverage
test-coverage: ## Run tests with coverage
	pytest tests/ --cov=services --cov=workers --cov=libs --cov-report=html
	@echo "✓ Coverage report generated in htmlcov/"

.PHONY: test-integration
test-integration: ## Run integration tests only
	pytest tests/ -v -m integration

.PHONY: lint
lint: ## Run code linters
	@echo "Running black..."
	black services/ workers/ libs/ --check
	@echo "Running flake8..."
	flake8 services/ workers/ libs/
	@echo "Running mypy..."
	mypy services/ workers/ libs/
	@echo "✓ All linters passed"

.PHONY: format
format: ## Format code with black
	black services/ workers/ libs/
	@echo "✓ Code formatted"

##@ Build

.PHONY: build-all
build-all: ## Build all Docker images
	@echo "Building all services..."
	@for service in services/*; do \
		if [ -d "$$service" ] && [ -f "$$service/Dockerfile" ]; then \
			svc_name=$$(basename $$service); \
			echo "Building $$svc_name..."; \
			docker build -t mlops/$$svc_name:dev -f $$service/Dockerfile .; \
		fi \
	done
	@echo "Building all workers..."
	@for worker in workers/*; do \
		if [ -d "$$worker" ] && [ -f "$$worker/Dockerfile" ]; then \
			worker_name=$$(basename $$worker); \
			echo "Building $$worker_name..."; \
			docker build -t mlops/$$worker_name:dev -f $$worker/Dockerfile .; \
		fi \
	done
	@echo "✓ All images built"

.PHONY: build-service-%
build-service-%: ## Build specific service (e.g., make build-service-control-plane-api)
	docker build -t mlops/$*:dev -f services/$*/Dockerfile .
	@echo "✓ Built service: $*"

.PHONY: build-worker-%
build-worker-%: ## Build specific worker (e.g., make build-worker-deploy-worker)
	docker build -t mlops/$*:dev -f workers/$*/Dockerfile .
	@echo "✓ Built worker: $*"

##@ Deployment

.PHONY: preflight
preflight: ## Run pre-flight deployment checks
	bash ./scripts/deployment/preflight-check.sh

.PHONY: create-ca
create-ca: ## Create mTLS CA certificate
	bash ./scripts/deployment/create-ca.sh

.PHONY: deploy
deploy: ## Deploy platform to Kubernetes
	bash ./scripts/deployment/deploy.sh

.PHONY: validate
validate: ## Validate deployment
	bash ./scripts/deployment/validate.sh

.PHONY: deploy-full
deploy-full: preflight create-ca deploy validate ## Full deployment (preflight, CA, deploy, validate)
	@echo "✓ Full deployment complete!"

##@ Kubernetes Operations

.PHONY: k8s-apply-base
k8s-apply-base: ## Apply base Kubernetes manifests
	kubectl apply -k deploy/k8s/mlops-saas/base/

.PHONY: k8s-apply-security
k8s-apply-security: ## Apply security components
	kubectl apply -k deploy/k8s/security/external-secrets/
	kubectl apply -k deploy/k8s/security/mtls/
	kubectl apply -k deploy/k8s/policies/kyverno/

.PHONY: k8s-apply-reliability
k8s-apply-reliability: ## Apply reliability components
	kubectl apply -k deploy/k8s/mlops-saas/base/pdbs/
	kubectl apply -k deploy/k8s/mlops-saas/base/hpas/
	kubectl apply -k deploy/k8s/autoscaling/cluster-autoscaler/

.PHONY: k8s-apply-observability
k8s-apply-observability: ## Apply observability stack
	kubectl apply -f deploy/k8s/observability/loki/loki.yaml
	kubectl apply -f deploy/k8s/observability/tempo/tempo.yaml
	kubectl apply -f deploy/k8s/observability/gpu-metrics/dcgm-exporter.yaml
	kubectl apply -f deploy/k8s/observability/alerts/prometheus-rules.yaml

.PHONY: k8s-status
k8s-status: ## Check Kubernetes deployment status
	@echo "Pods:"
	kubectl get pods -n mlops-system
	@echo "\nHPAs:"
	kubectl get hpa -n mlops-system
	@echo "\nPDBs:"
	kubectl get pdb -n mlops-system
	@echo "\nExternal Secrets:"
	kubectl get externalsecret -n mlops-system

.PHONY: k8s-logs-%
k8s-logs-%: ## View logs for specific service (e.g., make k8s-logs-control-plane-api)
	kubectl logs -n mlops-system -l app=$* -f

.PHONY: k8s-restart-%
k8s-restart-%: ## Restart specific service (e.g., make k8s-restart-control-plane-api)
	kubectl rollout restart deployment/$* -n mlops-system
	@echo "✓ Restarted $*"

.PHONY: k8s-delete
k8s-delete: ## Delete all platform resources from Kubernetes
	kubectl delete -k deploy/k8s/mlops-saas/base/ || true
	@echo "⚠️  Platform deleted"

##@ Kind (Local Kubernetes)

.PHONY: kind-up
kind-up: ## Create Kind cluster
	bash ./scripts/kind/up.sh

.PHONY: kind-down
kind-down: ## Delete Kind cluster
	kind delete cluster --name $(KIND_CLUSTER_NAME)

.PHONY: kind-load
kind-load: build-all ## Load images into Kind cluster
	@echo "Loading images into Kind..."
	@for service in services/*; do \
		if [ -d "$$service" ]; then \
			svc_name=$$(basename $$service); \
			kind load docker-image mlops/$$svc_name:dev --name $(KIND_CLUSTER_NAME); \
		fi \
	done
	@for worker in workers/*; do \
		if [ -d "$$worker" ]; then \
			worker_name=$$(basename $$worker); \
			kind load docker-image mlops/$$worker_name:dev --name $(KIND_CLUSTER_NAME); \
		fi \
	done
	@echo "✓ Images loaded into Kind"

##@ Monitoring

.PHONY: port-forward-api
port-forward-api: ## Port-forward control-plane-api (localhost:8000)
	kubectl port-forward -n mlops-system svc/control-plane-api 8000:8000

.PHONY: port-forward-prometheus
port-forward-prometheus: ## Port-forward Prometheus (localhost:9090)
	kubectl port-forward -n mlops-system svc/prometheus-operated 9090:9090

.PHONY: port-forward-grafana
port-forward-grafana: ## Port-forward Grafana (localhost:3000)
	kubectl port-forward -n mlops-system svc/grafana 3000:3000

.PHONY: port-forward-mlflow
port-forward-mlflow: ## Port-forward MLflow (localhost:5000)
	kubectl port-forward -n mlops-system svc/mlflow 5000:5000

##@ Documentation

.PHONY: docs-serve
docs-serve: ## Serve documentation locally
	@echo "Documentation available:"
	@echo "  README.md"
	@echo "  HARDENING_GUIDE.md"
	@echo "  CHANGELOG.md"
	@echo "  docs/PLATFORM_COMPARISON.md"
	@echo "  docs/ENVIRONMENT_VARIABLES.md"

##@ Cleanup

.PHONY: clean
clean: ## Clean build artifacts
	find . -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
	find . -type f -name "*.pyc" -delete
	find . -type f -name "*.pyo" -delete
	find . -type d -name "*.egg-info" -exec rm -rf {} + 2>/dev/null || true
	find . -type d -name ".pytest_cache" -exec rm -rf {} + 2>/dev/null || true
	find . -type d -name ".mypy_cache" -exec rm -rf {} + 2>/dev/null || true
	rm -rf htmlcov/
	@echo "✓ Cleaned build artifacts"

.PHONY: clean-docker
clean-docker: ## Clean Docker images and volumes
	$(DOCKER_COMPOSE) down -v
	docker image prune -f
	@echo "✓ Cleaned Docker artifacts"

##@ CI/CD

.PHONY: ci-lint
ci-lint: lint ## Run CI lint checks

.PHONY: ci-test
ci-test: test ## Run CI tests

.PHONY: ci-build
ci-build: build-all ## Run CI build

.PHONY: ci
ci: ci-lint ci-test ci-build ## Run full CI pipeline
	@echo "✓ CI pipeline complete"

##@ Utilities

.PHONY: requirements
requirements: ## Generate requirements.txt from all services
	@echo "Generating requirements..."
	@for service in services/*; do \
		if [ -f "$$service/requirements.txt" ]; then \
			echo "# $$(basename $$service)" >> all-requirements.txt; \
			cat $$service/requirements.txt >> all-requirements.txt; \
			echo "" >> all-requirements.txt; \
		fi \
	done
	@echo "✓ Requirements generated in all-requirements.txt"

.PHONY: version
version: ## Show platform version
	@echo "MLOps Platform v2.1.0 (Production-Ready)"

.PHONY: check-deps
check-deps: ## Check if required tools are installed
	@echo "Checking dependencies..."
	@command -v docker >/dev/null 2>&1 || { echo "ERROR: docker not installed"; exit 1; }
	@command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl not installed"; exit 1; }
	@command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 not installed"; exit 1; }
	@echo "✓ All required tools installed"

.PHONY: security-scan
security-scan: ## Run security scan on Docker images
	@echo "Running Trivy security scan..."
	@for service in services/*; do \
		if [ -d "$$service" ]; then \
			svc_name=$$(basename $$service); \
			echo "Scanning $$svc_name..."; \
			trivy image mlops/$$svc_name:dev --severity HIGH,CRITICAL || true; \
		fi \
	done
	@echo "✓ Security scan complete"

##@ Database

.PHONY: db-migrate
db-migrate: ## Run database migrations
	@echo "Running migrations..."
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0001_core.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0002_idempotency.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0003_gpu_jobs.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0004_gpu_scheduler.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0005_feature_store_tenants.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0006_llm_modules.sql
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops -f migrations/0007_endpoints_runtime_config.sql
	@echo "✓ Migrations complete"

.PHONY: db-shell
db-shell: ## Connect to PostgreSQL shell
	PGPASSWORD=postgres psql -h localhost -U postgres -d mlops

##@ Quick Start

.PHONY: quickstart
quickstart: check-deps kind-up build-all kind-load k8s-apply-base ## Quick start (creates Kind cluster and deploys platform)
	@echo ""
	@echo "✅ Platform deployed to Kind cluster!"
	@echo ""
	@echo "Test the API:"
	@echo "  kubectl port-forward -n mlops-system svc/control-plane-api 8000:8000"
	@echo "  curl -H 'X-Tenant-Id: 11111111-1111-1111-1111-111111111111' -H 'X-Project-Id: 00000000-0000-0000-0000-000000000001' -H 'X-User-Id: demo' http://localhost:8000/api/v1/overview"
	@echo ""
	@echo "Next steps:"
	@echo "  make k8s-status       # Check deployment status"
	@echo "  make k8s-logs-<svc>   # View service logs"
	@echo "  make port-forward-*   # Access services locally"

