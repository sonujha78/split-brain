CREATE TABLE IF NOT EXISTS orders (
    client_ref uuid PRIMARY KEY,
    amount     integer NOT NULL CHECK (amount > 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
