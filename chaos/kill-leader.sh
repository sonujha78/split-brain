#!/usr/bin/env bash
# Kill the current leader under load, then measure the impact.
dc="docker compose -f compose/docker-compose.yml"
for n in pg1 pg2 pg3; do $dc exec -T $n curl -fs localhost:8008/primary >/dev/null </dev/null && leader=$n; done
[ -n "$leader" ] || { echo "no leader found"; exit 1; }
mkdir -p results && rm -f results/acked.log
DURATION=120s $dc run --rm -T --user "$(id -u):$(id -g)" k6 </dev/null >results/k6-summary.txt 2>&1 &
sleep 20
echo "$(date +%T) killing leader $leader"
$dc kill $leader
wait
grep -E 'checks|http_req_failed|dropped_iterations' results/k6-summary.txt
$dc start $leader
sleep 20
bash verify/check-lost.sh
$dc exec -T pg1 /opt/patroni/bin/patronictl -c /etc/patroni.yml list </dev/null
