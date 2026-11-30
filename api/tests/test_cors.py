from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def preflight(origin: str):
    return client.options(
        "/health",
        headers={"Origin": origin, "Access-Control-Request-Method": "GET"},
    )


def test_allowed_origin() -> None:
    response = preflight("http://localhost:3000")
    assert response.headers["access-control-allow-origin"] == "http://localhost:3000"


def test_other_origin_rejected() -> None:
    response = preflight("https://evil.example")
    assert "access-control-allow-origin" not in response.headers
