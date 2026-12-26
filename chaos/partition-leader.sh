#!/usr/bin/env bash
# Cut the leader off the network under load and watch for split brain.
dc="docker compose -f compose/docker-compose.yml"
net=split-brain_default
role() {
  r=$($dc exec -T $1 psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null 2>/dev/null)
  case "$r" in f) echo PRIMARY ;; t) echo replica ;; *) echo down ;; esac
}
for n in pg1 pg2 pg3; do [ "$(role $n)" = PRIMARY ] && leader=$n; done
[ -n "$leader" ] || { echo "no leader found"; exit 1; }
cid=$($dc ps -q $leader)
mkdir -p results && rm -f results/acked.log
DURATION=120s $dc run --rm -T --user "$(id -u):$(id -g)" k6 </dev/null >results/k6-summary.txt 2>&1 &
sleep 20
echo "$(date +%T) isolating leader $leader"
docker network disconnect $net $cid
trap 'docker network connect --alias $leader $net $cid 2>/dev/null' EXIT
end=$((SECONDS + 60))
while [ $SECONDS -lt $end ]; do
  line=""; count=0
  for n in pg1 pg2 pg3; do s=$(role $n); line="$line $n=$s"; [ $s = PRIMARY ] && count=$((count + 1)); done
  [ $count -gt 1 ] && line="$line  <-- SPLIT BRAIN"
  echo "$(date +%T)$line"
  sleep 3
done
echo "$(date +%T) healing network"
docker network connect --alias $leader $net $cid
wait
grep -E 'checks|http_req_failed|dropped_iterations' results/k6-summary.txt
sleep 20
bash verify/check-lost.sh
$dc exec -T pg1 /opt/patroni/bin/patronictl -c /etc/patroni.yml list </dev/null
