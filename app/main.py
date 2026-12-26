from uuid import UUID

import psycopg
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

app = FastAPI(title="orders-api")


class Order(BaseModel):
    client_ref: UUID
    amount: int = Field(gt=0)


def db():
    # Connection settings come from PG* environment variables.
    return psycopg.connect(autocommit=True, connect_timeout=3, prepare_threshold=None)


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/orders", status_code=201)
def create_order(order: Order):
    try:
        with db() as conn:
            conn.execute(
                "INSERT INTO orders (client_ref, amount) VALUES (%s, %s) "
                "ON CONFLICT (client_ref) DO NOTHING",
                (order.client_ref, order.amount),
            )
    except psycopg.OperationalError as exc:
        print(f"db error: {exc}", flush=True)
        raise HTTPException(503, "database unavailable")
    except psycopg.errors.ReadOnlySqlTransaction as exc:
        print(f"read-only: {exc}", flush=True)
        raise HTTPException(503, "database read-only")
    return {"client_ref": order.client_ref}
