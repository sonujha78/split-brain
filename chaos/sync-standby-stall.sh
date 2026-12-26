#!/usr/bin/env bash
# Freeze the sync standby, then both replicas, and watch writes and sync state.
dc="docker compose -f compose/docker-compose.yml"
sql() { $dc exec -T $1 psql -U postgres -Atc "$2" </dev/null 2>/dev/null; }
for n in pg1 pg2 pg3; do [ "$(sql $n 'select pg_is_in_recovery()')" = f ] && leader=$n; done
[ -n "$leader" ] || { echo "no leader found"; exit 1; }
sync=$(sql $leader "select application_name from pg_stat_replication where sync_state='sync'")
[ -n "$sync" ] || { echo "no sync standby"; exit 1; }
for n in pg1 pg2 pg3; do [ $n != $leader ] && [ $n != $sync ] && other=$n; done
trap '$dc unpause $sync $other >/dev/null 2>&1' EXIT
probe() {
  w=$(curl -s -o /dev/null -m 5 -w '%{http_code}' -X POST localhost:8000/orders -H 'Content-Type: application/json' -d "{\"client_ref\":\"$(cat /proc/sys/kernel/random/uuid)\",\"amount\":100}")
  echo "$(date +%T) write=$w sync_names='$(sql $leader 'show synchronous_standby_names')'"
}
watch_for() { end=$((SECONDS + $1)); while [ $SECONDS -lt $end ]; do probe; sleep 3; done; }
echo "leader=$leader sync=$sync other=$other"; probe
echo "$(date +%T) pausing sync standby $sync"; $dc pause $sync
watch_for 45
echo "$(date +%T) pausing second replica $other"; $dc pause $other
watch_for 45
echo "$(date +%T) unpausing both"; $dc unpause $sync $other
watch_for 30
$dc exec -T $leader /opt/patroni/bin/patronictl -c /etc/patroni.yml list </dev/null
