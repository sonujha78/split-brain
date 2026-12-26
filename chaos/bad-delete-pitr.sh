#!/usr/bin/env bash
# Delete all orders, then recover them with PITR on a side instance.
set -euo pipefail
dc="docker compose -f compose/docker-compose.yml"
set -a; . compose/.env; set +a
L=""
for n in pg1 pg2 pg3; do [ "$($dc exec -T $n psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null)" = f ] && L=$n; done
[ -n "$L" ] || { echo "no leader"; exit 1; }
sql() { $dc exec -T $L psql -U postgres -d orders -v ON_ERROR_STOP=1 -Atc "$1" </dev/null; }
info=$($dc exec -T $L pgbackrest --stanza=main info </dev/null)
grep -q 'full backup' <<<"$info" || { echo "no backup, aborting"; exit 1; }

echo "orders before: $(sql 'select count(*) from orders')"
T=$(sql 'select now()'); echo "recovery target: $T"
sleep 5
sql 'delete from orders'
start=$(date +%s)
echo "orders after delete: $(sql 'select count(*) from orders')"
for i in 1 2 3 4 5; do
  curl -fsS -o /dev/null -X POST localhost:8000/orders -H 'Content-Type: application/json' -d "{\"client_ref\":\"$(cat /proc/sys/kernel/random/uuid)\",\"amount\":100}"
done
echo "new orders after delete: $(sql 'select count(*) from orders')"
sql 'select pg_switch_wal()' >/dev/null; sleep 10

docker rm -f pitr >/dev/null 2>&1 || true
docker run -d --name pitr --network split-brain_default -e PGBACKREST_REPO1_S3_KEY_SECRET="$S3_SECRET_KEY" \
  -v "$PWD/config/pgbackrest/pgbackrest.conf:/etc/pgbackrest/pgbackrest.conf:ro" \
  -v "$PWD/certs/public.crt:/etc/pgbackrest/ca.crt:ro" \
  --entrypoint sleep split-brain/patroni:local infinity >/dev/null
data=/var/lib/postgresql/patroni/data
docker exec pitr mkdir -m 700 $data
docker exec pitr pgbackrest --stanza=main --type=time --target="$T" --target-action=promote restore
docker exec pitr /usr/lib/postgresql/16/bin/pg_ctl -D $data -l /tmp/pg.log -w -t 120 \
  -o "-c archive_mode=off -c synchronous_standby_names='' -c listen_addresses=localhost" start
until [ "$(docker exec pitr psql -U postgres -Atc 'select pg_is_in_recovery()')" = f ]; do sleep 2; done
echo "orders in restored copy: $(docker exec pitr psql -U postgres -d orders -Atc 'select count(*) from orders')"

{
  echo 'CREATE TEMP TABLE rec (LIKE orders);'
  echo 'COPY rec FROM STDIN;'
  docker exec pitr psql -U postgres -d orders -qc 'COPY orders TO STDOUT'
  echo '\.'
  echo 'INSERT INTO orders SELECT * FROM rec ON CONFLICT (client_ref) DO NOTHING;'
} | $dc exec -T $L psql -U postgres -d orders -v ON_ERROR_STOP=1 -q
echo "orders after recovery: $(sql 'select count(*) from orders')"
echo "recovery took $(( $(date +%s) - start ))s"
docker rm -f pitr >/dev/null
