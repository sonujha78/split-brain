#!/usr/bin/env bash
# Make replicas fall behind, kill the primary, and count lost orders.
dc="docker compose -f compose/docker-compose.yml"
net=split-brain_default
ctl() { $dc exec -T pg1 /opt/patroni/bin/patronictl -c /etc/patroni.yml "$@" </dev/null; }
leader=""; replicas=()
for n in pg1 pg2 pg3; do
  r=$($dc exec -T $n psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null)
  if [ "$r" = f ]; then leader=$n; else replicas+=($n); fi
done
[ -n "$leader" ] && [ ${#replicas[@]} -eq 2 ] || { echo "cluster not healthy"; exit 1; }
declare -A cid
for n in "${replicas[@]}"; do cid[$n]=$($dc ps -q $n); done
reconnect() { for n in "${replicas[@]}"; do docker network connect --alias $n $net ${cid[$n]} 2>/dev/null; done; }
trap reconnect EXIT

ctl edit-config -s maximum_lag_on_failover=104857600 --force
sleep 15
mkdir -p results && rm -f results/acked.log
DURATION=120s $dc run --rm -T --user "$(id -u):$(id -g)" k6 </dev/null >results/k6-summary.txt 2>&1 &
sleep 20
echo "$(date +%T) isolating replicas ${replicas[*]}"
for n in "${replicas[@]}"; do docker network disconnect $net ${cid[$n]}; done
sleep 15
echo "$(date +%T) killing leader $leader"
$dc kill $leader
reconnect
wait
grep -E 'checks|http_req_failed' results/k6-summary.txt
$dc start $leader
sleep 30
bash verify/check-lost.sh
ctl edit-config -s maximum_lag_on_failover=1048576 --force
ctl list
