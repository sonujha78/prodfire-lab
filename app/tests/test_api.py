from fastapi.testclient import TestClient

from main import app

client = TestClient(app)

def test_health():
    assert client.get("/health").status_code == 200

def test_rejects_invalid_quantity():
    r = client.post("/orders", json={"item": "book", "quantity": 0})
    assert r.status_code == 422

def test_metrics_exposed():
    assert "http_requests_total" in client.get("/metrics").text
