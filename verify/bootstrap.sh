#!/usr/bin/env bash
# Build the whole lab from an empty machine.
set -euo pipefail
dc="docker compose -f compose/docker-compose.yml"
if [ ! -f compose/.env ]; then
  for k in PG_SUPERUSER_PASSWORD PG_REPLICATION_PASSWORD APP_DB_PASSWORD S3_SECRET_KEY; do
    echo "$k=$(openssl rand -hex 20)"
  done > compose/.env
fi
if [ ! -f certs/public.crt ]; then
  mkdir -p certs
  openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=s3" -addext "subjectAltName=DNS:s3" \
    -keyout certs/private.key -out certs/public.crt 2>/dev/null
  chmod 644 certs/private.key
fi
mkdir -p results
set -a; . compose/.env; set +a
$dc up -d --build --wait
ansible-playbook ansible/health.yml
sleep 5
$dc exec -T -e APP_PW="$APP_DB_PASSWORD" pg1 sh -c 'PGPASSWORD=$PATRONI_SUPERUSER_PASSWORD psql -h haproxy -p 5000 -U postgres -v ON_ERROR_STOP=1 -v pw="$APP_PW"' <<'SQL'
SELECT format('CREATE ROLE app LOGIN PASSWORD %L', :'pw') WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app') \gexec
SELECT 'CREATE DATABASE orders OWNER app' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'orders') \gexec
SQL
$dc exec -T -e PGPASSWORD="$APP_DB_PASSWORD" pg1 psql -h pgbouncer -p 6432 -U app -d orders -v ON_ERROR_STOP=1 < app/schema.sql
until $dc exec -T s3 mcli --insecure alias set local https://localhost:9000 pgbackrest "$S3_SECRET_KEY" </dev/null >/dev/null 2>&1; do sleep 2; done
$dc exec -T s3 mcli --insecure mb --ignore-existing local/pg-backups </dev/null
for n in pg1 pg2 pg3; do
  if [ "$($dc exec -T $n psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null)" = f ]; then
    $dc exec -T $n pgbackrest --stanza=main stanza-create </dev/null
  fi
done
