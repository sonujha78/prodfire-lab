import os
import pika

URL = os.getenv("RABBITMQ_URL", "amqp://guest:guest@rabbitmq:5672/")

def connect():
    params = pika.URLParameters(URL)
    params.socket_timeout = 2
    conn = pika.BlockingConnection(params)
    ch = conn.channel()
    ch.queue_declare("orders.dead", durable=True)
    ch.queue_declare("orders", durable=True, arguments={
        "x-dead-letter-exchange": "",
        "x-dead-letter-routing-key": "orders.dead",
    })
    return conn, ch
