#!/usr/bin/env bash
# Stop one async replica, generate WAL and watch its slot retain it.
dc="docker compose -f compose/docker-compose.yml"
sql() { $dc exec -T $1 psql -U postgres -Atc "$2" </dev/null 2>/dev/null; }
for n in pg1 pg2 pg3; do [ "$(sql $n 'select pg_is_in_recovery()')" = f ] && leader=$n; done
[ -n "$leader" ] || { echo "no leader found"; exit 1; }
sync=$(sql $leader "select application_name from pg_stat_replication where sync_state='sync'")
for n in pg1 pg2 pg3; do [ $n != $leader ] && [ $n != "$sync" ] && victim=$n; done
trap '$dc start $victim >/dev/null 2>&1; sql $leader "drop table if exists wal_junk"' EXIT
report() {
  echo "$(date +%T) $1 | pg_wal=$($dc exec -T $leader du -sh /var/lib/postgresql/patroni/data/pg_wal </dev/null | cut -f1)"
  sql $leader "select slot_name, active, wal_status, pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) as retained from pg_replication_slots order by 1"
}
echo "leader=$leader sync=$sync stopping=$victim"
report before
$dc stop $victim; sleep 40
sql $leader "create table if not exists wal_junk(t text)"
for i in 1 2 3; do
  sql $leader "insert into wal_junk select repeat(md5(random()::text), 50) from generate_series(1,200000)" >/dev/null
  sql $leader "checkpoint" >/dev/null
  report "round $i"
done
$dc start $victim; sleep 30
report "after restart"
$dc exec -T $leader /opt/patroni/bin/patronictl -c /etc/patroni.yml list </dev/null
