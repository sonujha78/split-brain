#!/usr/bin/env bash
# Stop 2 of 3 etcd members and watch what happens to a healthy database.
dc="docker compose -f compose/docker-compose.yml"
role() {
  r=$($dc exec -T $1 psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null 2>/dev/null)
  case "$r" in f) echo PRIMARY ;; t) echo replica ;; *) echo down ;; esac
}
probe() {
  w=$(curl -s -o /dev/null -m 5 -w '%{http_code}' -X POST localhost:8000/orders -H 'Content-Type: application/json' -d "{\"client_ref\":\"$(cat /proc/sys/kernel/random/uuid)\",\"amount\":100}")
  $dc exec -T pg1 sh -c 'PGPASSWORD=$PATRONI_SUPERUSER_PASSWORD PGCONNECT_TIMEOUT=3 psql -h haproxy -p 5001 -U postgres -d orders -Atc "select 1"' </dev/null >/dev/null 2>&1 && rd=ok || rd=FAIL
  echo "$(date +%T) pg1=$(role pg1) pg2=$(role pg2) pg3=$(role pg3) write=$w read=$rd"
}
trap '$dc start etcd2 etcd3 >/dev/null 2>&1' EXIT
probe
echo "$(date +%T) stopping etcd2 and etcd3"
$dc stop etcd2 etcd3
end=$((SECONDS + 60))
while [ $SECONDS -lt $end ]; do probe; sleep 3; done
echo "$(date +%T) restoring etcd"
$dc start etcd2 etcd3
for i in $(seq 1 10); do probe; sleep 3; done
$dc exec -T pg1 /opt/patroni/bin/patronictl -c /etc/patroni.yml list </dev/null
