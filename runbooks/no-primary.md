# Runbook: NoPrimary

1. Check the cluster: `patronictl -c /etc/patroni.yml list`
2. Check etcd quorum: `etcdctl endpoint status -w table` (all endpoints)
3. Check logs of the old leader: `docker compose logs --tail=100 <node>`
4. Wait one ttl (30s) for automatic failover.
5. If no leader appears, restore etcd quorum first. Do not promote PostgreSQL by hand.
6. After recovery, run `verify/check-lost.sh` and confirm one primary only.
