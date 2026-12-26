#!/usr/bin/env bash
# Kill the leader and compare "new primary ready" with "first successful write".
dc="docker compose -f compose/docker-compose.yml"
is_primary() { [ "$($dc exec -T $1 psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null 2>/dev/null)" = f ]; }
for n in pg1 pg2 pg3; do is_primary $n && leader=$n; done
[ -n "$leader" ] || { echo "no leader found"; exit 1; }
trap '$dc start $leader >/dev/null 2>&1' EXIT
since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "$(date +%T) killing leader $leader"
$dc kill $leader
end=$((SECONDS + 90)); new=""; ok=0
while [ $SECONDS -lt $end ] && [ $ok -lt 5 ]; do
  if [ -z "$new" ]; then
    for n in pg1 pg2 pg3; do [ $n != $leader ] && is_primary $n && new=$n; done
    [ -n "$new" ] && echo "$(date +%T) new primary: $new"
  fi
  w=$(curl -s -o /dev/null -m 5 -w '%{http_code}' -X POST localhost:8000/orders -H 'Content-Type: application/json' -d "{\"client_ref\":\"$(cat /proc/sys/kernel/random/uuid)\",\"amount\":100}")
  echo "$(date +%T) write=$w"
  [ "$w" = 201 ] && ok=$((ok + 1)) || ok=0
  sleep 1
done
echo "--- api errors"
$dc logs --no-log-prefix --since $since api | grep -E 'db error|read-only|Error' | sort | uniq -c | sort -rn | head -8
echo "--- pgbouncer warnings"
$dc logs --no-log-prefix --since $since pgbouncer | grep -E 'WARNING|ERROR|closing because' | sed -E 's/^.*(LOG|WARNING|ERROR) /\1 /; s/[SC]-0x[0-9a-f]+: //; s/@[0-9.:]+//' | sort | uniq -c | sort -rn | head -10
