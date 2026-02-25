"""Pytest configuration and fixtures."""
import pytest
import os

# Set test environment
os.environ["POSTGRES_HOST"] = "localhost"
os.environ["POSTGRES_PORT"] = "5432"
os.environ["POSTGRES_USER"] = "test"
os.environ["POSTGRES_PASSWORD"] = "test"
os.environ["POSTGRES_DB"] = "test_mlops"
os.environ["NATS_URL"] = "nats://localhost:4222"
os.environ["AUTH_MODE"] = "passthrough"

@pytest.fixture
def test_headers():
    """Standard test headers with tenancy."""
    return {
        "X-Tenant-Id": "test-tenant",
        "X-Project-Id": "test-project",
        "X-User-Id": "test-user",
        "X-Roles": "admin"
    }
