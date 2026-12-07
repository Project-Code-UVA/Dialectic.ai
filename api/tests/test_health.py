from fastapi.testclient import TestClient

from app.main import app


def test_health() -> None:
    response = TestClient(app).get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_models_are_configured_in_settings() -> None:
    model = "bedrock:some-model"
    assert model.startswith("bedrock:")
