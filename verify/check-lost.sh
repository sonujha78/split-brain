#!/usr/bin/env bash
# Count orders that were acknowledged to the client but are missing in the database.
dc="docker compose -f compose/docker-compose.yml"
echo "acknowledged: $(grep -c 'ACK ' results/acked.log)"
{
  echo 'CREATE TEMP TABLE acked(id uuid);'
  echo 'COPY acked FROM STDIN;'
  grep -oP 'ACK \K[0-9a-f-]{36}' results/acked.log
  echo '\.'
  echo "SELECT 'lost: ' || count(*) FROM acked a LEFT JOIN orders o ON o.client_ref = a.id WHERE o.client_ref IS NULL;"
} | $dc exec -T pg1 sh -c 'PGPASSWORD=$PATRONI_SUPERUSER_PASSWORD psql -h haproxy -p 5000 -U postgres -d orders -qAt'
