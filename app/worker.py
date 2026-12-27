import os
import time

import psycopg

import mq

DB = os.getenv("DATABASE_URL", "postgresql://app:app@postgres:5432/orders")
DELAY = float(os.getenv("WORKER_DELAY", "0.1"))

def handle(ch, method, props, body):
    try:
        time.sleep(DELAY)
        with psycopg.connect(DB) as db:
            db.execute("UPDATE orders SET status = 'done' WHERE id = %s", (int(body),))
        ch.basic_ack(method.delivery_tag)
    except Exception as exc:
        print(f"failed order={body!r} error={exc}", flush=True)
        ch.basic_nack(method.delivery_tag, requeue=False)

while True:
    try:
        conn, ch = mq.connect()
        ch.basic_qos(prefetch_count=10)
        ch.basic_consume("orders", handle)
        print("worker ready", flush=True)
        ch.start_consuming()
    except Exception as exc:
        print(f"queue connection lost: {exc}", flush=True)
        time.sleep(3)
