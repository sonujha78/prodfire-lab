import os
import time
from contextlib import asynccontextmanager

import redis
from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

import mq

pool = ConnectionPool(
    os.getenv("DATABASE_URL", "postgresql://app:app@postgres:5432/orders"),
    min_size=1, max_size=int(os.getenv("DB_POOL_SIZE", "10")),
    timeout=3, open=False,
)
cache = redis.Redis.from_url(
    os.getenv("REDIS_URL", "redis://redis:6379/0"),
    socket_timeout=0.2, socket_connect_timeout=0.2, decode_responses=True,
)
VERSION = os.getenv("APP_VERSION", "dev")
BROKEN = os.getenv("BROKEN", "false") == "true"

REQUESTS = Counter("http_requests_total", "Requests", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Latency", ["path"])

@asynccontextmanager
async def lifespan(app):
    pool.open(wait=True, timeout=30)
    with pool.connection() as db:
        db.execute("SELECT pg_advisory_xact_lock(1)")
        db.execute("""CREATE TABLE IF NOT EXISTS orders (
            id SERIAL PRIMARY KEY, item TEXT NOT NULL,
            quantity INT NOT NULL, status TEXT NOT NULL DEFAULT 'pending')""")
    yield
    pool.close()

app = FastAPI(lifespan=lifespan)

class Order(BaseModel):
    item: str = Field(min_length=1, max_length=100)
    quantity: int = Field(gt=0, le=100)

@app.middleware("http")
async def metrics_middleware(request: Request, call_next):
    start, status = time.perf_counter(), 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        route = request.scope.get("route")
        path = route.path if route else "unmatched"
        REQUESTS.labels(request.method, path, status).inc()
        LATENCY.labels(path).observe(time.perf_counter() - start)

@app.get("/health")
def health():
    return {"status": "ok", "version": VERSION}

@app.get("/ready")
def ready():
    if BROKEN:
        raise HTTPException(503, "broken release")
    try:
        with pool.connection() as db:
            db.execute("SELECT 1")
    except Exception:
        raise HTTPException(503, "database unavailable")
    return {"status": "ready"}

@app.post("/orders", status_code=201)
def create_order(order: Order):
    if BROKEN or os.getenv("FAIL_ORDERS") == "true":
        raise HTTPException(500, "broken release")
    with pool.connection() as db:
        order_id = db.execute(
            "INSERT INTO orders (item, quantity) VALUES (%s, %s) RETURNING id",
            (order.item, order.quantity)).fetchone()[0]
    try:
        conn, ch = mq.connect()
        ch.basic_publish("", "orders", str(order_id))
        conn.close()
    except Exception:
        raise HTTPException(503, "queue unavailable")
    return {"id": order_id, "status": "pending"}

@app.get("/orders/{order_id}")
def get_order(order_id: int):
    key = f"order:{order_id}"
    try:
        if status := cache.get(key):
            return {"id": order_id, "status": status}
    except redis.RedisError:
        pass
    with pool.connection() as db:
        row = db.execute("SELECT status FROM orders WHERE id = %s", (order_id,)).fetchone()
    if not row:
        raise HTTPException(404, "order not found")
    try:
        cache.set(key, row[0], ex=5)
    except redis.RedisError:
        pass
    return {"id": order_id, "status": row[0]}

@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)

LEAK = []

@app.post("/debug/leak")
def leak():
    # lab only: returns 404 unless the flag file exists inside the container
    if not os.path.exists("/tmp/enable_leak"):
        raise HTTPException(404)
    LEAK.append(b"x" * (50 * 1024 * 1024))
    return {"chunks": len(LEAK)}
