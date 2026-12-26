# Split Brain: PostgreSQL Failover Incident Lab

![failover-smoke-test](https://github.com/sonujha78/split-brain/actions/workflows/failover.yml/badge.svg)

A highly available PostgreSQL cluster that is broken on purpose, measured, fixed and tested again. Nine production-style incidents, each with a script and a postmortem. No Kubernetes.

> This is a hands-on lab on a single machine, not a production system. All numbers below come from lab runs.

## Contents

- [Why this project](#why-this-project)
- [Architecture](#architecture)
- [Components](#components)
- [Quick start](#quick-start)
- [How it was built](#how-it-was-built)
- [Incidents and results](#incidents-and-results)
- [Final configuration](#final-configuration)
- [Monitoring, backup and automation](#monitoring-backup-and-automation)
- [Repository layout](#repository-layout)
- [Known limits](#known-limits)

## Why this project

A payments-style service writes orders all day. When the primary database fails, the team must answer:

- Did a replica take over, and how long were writes down?
- Were acknowledged orders lost?
- Were two nodes writable at once (split brain)?
- Why is the application still failing after the database recovered?
- Can we get back data that someone deleted?

Having replicas does not answer these. Testing does.

## Architecture

```mermaid
flowchart LR
    k6["k6 load"] --> api["Orders API<br/>FastAPI"]
    api --> bouncer["PgBouncer<br/>pooling"]
    bouncer --> proxy["HAProxy<br/>5000 write, 5001 read"]
    proxy -->|writes| leader[("PostgreSQL<br/>leader")]
    proxy -->|reads| replicas[("2 replicas")]
    leader -->|synchronous and async streaming| replicas
    leader -->|WAL and backups| s3[("S3 storage<br/>Silo")]
```

### Control plane

Each PostgreSQL node runs a Patroni agent. The agent holding the leader key in etcd is the primary. HAProxy asks every agent which role it has.

```mermaid
flowchart TB
    subgraph etcd["etcd quorum, 3 members"]
        e1["etcd1"] --- e2["etcd2"] --- e3["etcd3"]
    end
    p1["pg1: Patroni + PostgreSQL"] <-->|leader lock| etcd
    p2["pg2: Patroni + PostgreSQL"] <-->|leader lock| etcd
    p3["pg3: Patroni + PostgreSQL"] <-->|leader lock| etcd
    ha["HAProxy"] -->|"GET /primary, /replica"| p1
    ha --> p2
    ha --> p3
    prom["Prometheus"] -->|scrape| p1
    prom -->|scrape| etcd
    prom -->|scrape| ha
    prom --> am["Alertmanager"]
```

### What happens during a failover

```mermaid
sequenceDiagram
    participant L as Old leader
    participant E as etcd
    participant R as Sync standby
    participant H as HAProxy
    participant P as PgBouncer
    L--xE: stops renewing the leader key
    Note over E: key expires after ttl of 30s
    R->>E: acquires the leader key
    R->>R: promotes to primary
    H->>R: GET /primary returns 200
    H-->>P: routes new connections to new primary
    P->>H: retries login every 1s
```

## Components

| Component | Why it is here |
| --- | --- |
| PostgreSQL 16 | The database: one leader, two replicas |
| Patroni 4.0.4 | Leader election, failover and cluster configuration |
| etcd 3.5, 3 members | Stores the leader lock; survives the loss of one member |
| HAProxy 3.0 | Sends writes to the leader and reads to replicas |
| PgBouncer | Pools many client connections into few database connections |
| FastAPI orders API | Idempotent inserts keyed by `client_ref` |
| k6 | Sends 50 orders per second and logs each acknowledged ID |
| pgBackRest | Full backups, WAL archive, point-in-time recovery |
| Silo | S3-compatible storage, a community fork of MinIO (upstream is archived) |
| Prometheus, Alertmanager | Metrics and alert rules |
| Ansible | Health check and safe switchover |
| GitHub Actions | Builds the cluster and tests failover on every push |

## Quick start

Requirements: Linux, Docker with Compose v2, `ansible-core`, `openssl`, `curl`. Run everything from the repository root.

```bash
git clone https://github.com/sonujha78/split-brain.git
cd split-brain
bash verify/bootstrap.sh
```

The script creates local secrets and certificates, starts the cluster, creates the database and prepares the backup repository.

Take the first backup, which Incident 9 needs:

```bash
dc="docker compose -f compose/docker-compose.yml"
for n in pg1 pg2 pg3; do
  if [ "$($dc exec -T $n psql -U postgres -Atc 'select pg_is_in_recovery()' </dev/null)" = f ]; then
    $dc exec -T $n pgbackrest --stanza=main --type=full backup </dev/null
  fi
done
```

Useful commands and addresses:

| What | Where |
| --- | --- |
| Cluster state | `docker compose -f compose/docker-compose.yml exec pg1 /opt/patroni/bin/patronictl -c /etc/patroni.yml list` |
| Orders API | http://localhost:8000 |
| HAProxy dashboard | http://localhost:7000 |
| Prometheus | http://localhost:9090 |
| Alertmanager | http://localhost:9093 |

To stop and delete everything: `docker compose -f compose/docker-compose.yml down -v`

## How it was built

1. **Consensus:** a 3-node etcd cluster.
2. **Database:** a custom PostgreSQL image with Patroni; one leader and two streaming replicas; a planned switchover to prove it.
3. **Routing:** HAProxy health checks against the Patroni REST API.
4. **Pooling:** PgBouncer in transaction mode.
5. **Application and load:** the orders API and a k6 baseline.
6. **Monitoring:** Prometheus scraping Patroni, etcd and HAProxy, with alert rules.
7. **Failure testing:** each incident scripted, measured and written up.
8. **Backups:** pgBackRest to S3 storage over TLS.
9. **Automation:** Ansible playbooks and a CI failover test.

### Healthy baseline

3001 requests at 50 per second, 0% failures, p95 latency 14.64 ms (measured with asynchronous replication).

## Incidents and results

```mermaid
flowchart LR
    a["Baseline"] --> b["Inject fault"] --> c["Observe alerts and logs"] --> d["Find root cause"] --> e["Fix"] --> f["Run the same test again"]
```

| # | Incident | Script | Result |
| --- | --- | --- | --- |
| 1 | Leader crash under load | `chaos/kill-leader.sh` | 4486 acknowledged, 0 lost, 22.98% requests failed |
| 2 | Leader network partition | `chaos/partition-leader.sh` | No split brain observed, 0 lost, 35.87% failed |
| 3 | etcd quorum loss | `chaos/etcd-quorum-loss.sh` | Writes stopped; with failsafe mode they continued |
| 4 | Lagging replicas, then crash | `chaos/replica-lag-loss.sh` | Async: **761 orders lost**. Sync: 0 |
| 5 | Sync standby stall | `chaos/sync-standby-stall.sh` | Strict mode closed an unprotected write window |
| 6 | Errors after failover | `chaos/failover-errors.sh` | New primary to first write: **18s to 1s** |
| 7 | Inactive replication slot | `chaos/slot-wal-growth.sh` | WAL grew 305M to 1.1G; then capped |
| 8 | Replica cannot rejoin | see postmortem | Rebuilt with `patronictl reinit` in 4s |
| 9 | `DELETE` without `WHERE` | `chaos/bad-delete-pitr.sh` | 22268 rows recovered in 15s |

Incidents 1 to 3 ran with asynchronous replication, before the change made in Incident 4. Each result is from a single run per setting.

Incident scripts show the behaviour of the **current** configuration. To see an original failure, turn its fix off first (for example, disable `synchronous_mode` and `synchronous_mode_strict` before Incident 4). Incident 9 deletes all orders in the lab before restoring them.

### 1. Leader crash

The leader was killed with SIGKILL. A replica took over automatically and the old leader rejoined. In a separate run the `NoPrimary` alert fired within about 16s and a new primary appeared after about 31s. [Postmortem](postmortems/01-primary-crash.md)

### 2. Network partition

The leader was disconnected but kept running. It could not renew its lock, stopped serving as primary, and only then was another node promoted. Sampling every 3 to 4 seconds never showed two primaries. [Postmortem](postmortems/02-network-partition.md)

### 3. etcd quorum loss

With 2 of 3 etcd members down, a healthy database became read-only, because the leader could not renew its lock. Reads kept working. `failsafe_mode` lets the leader continue only if it can reach all Patroni members. [Postmortem](postmortems/03-etcd-quorum-loss.md)

### 4. Data loss with asynchronous replication

Replicas were cut off, the leader kept accepting orders and was then killed. A lagging replica was promoted and the old leader was rewound to match it. Clients had received `201 Created` for 761 orders that no longer existed. Synchronous replication prevented the loss in the repeat test. [Postmortem](postmortems/04-replica-lag-data-loss.md)

### 5. Synchronous standby stall

Without strict mode, freezing both replicas made Patroni switch synchronous replication off after a stall of about 27s, and writes existed only on the leader. With `synchronous_mode_strict`, writes stay blocked until a standby returns. [Postmortem](postmortems/05-sync-standby-stall.md)

### 6. Errors after the database recovered

PgBouncer cached the failed server login and waited `server_login_retry` (default 15s). Lowering it to 1s removed the delay. [Postmortem](postmortems/06-errors-after-failover.md)

### 7 and 8. WAL growth and rebuild

A stopped replica's slot made the leader keep WAL. `max_slot_wal_keep_size` protects the disk, but a replica that falls too far behind loses its slot and must be rebuilt. [Postmortem 7](postmortems/07-slot-wal-growth.md), [Postmortem 8](postmortems/08-replica-cannot-rejoin.md)

### 9. Point-in-time recovery

Replicas copy a bad `DELETE`, so they are not a backup. The data was restored to a separate instance and the missing rows copied back, keeping the orders written after the delete.

```mermaid
flowchart LR
    live[("Live cluster")] -->|WAL archive and full backup| repo[("S3 repository")]
    bad["DELETE without WHERE"] --> live
    repo -->|restore to the time before the delete| side[("Temporary instance")]
    side -->|copy missing rows| live
```

[Postmortem](postmortems/09-bad-delete-pitr.md), [Runbook](runbooks/accidental-delete.md)

## Final configuration

| Setting | Value | Reason | Cost |
| --- | --- | --- | --- |
| `ttl` / `loop_wait` / `retry_timeout` | 30 / 10 / 10 | Patroni timing for leader election | About 30s to replace a dead leader |
| `failsafe_mode` | true | Survive an etcd outage | Needs all members reachable |
| `synchronous_mode` + `strict` | true | No unprotected commits | Writes stop without a standby |
| `max_slot_wal_keep_size` | 512MB | Protect the disk | Slow replicas need a rebuild |
| `server_login_retry` | 1 | Fast reconnect after failover | More retries while the database is down |

A request that times out may still be committed, so clients must retry with the same `client_ref`.

## Monitoring, backup and automation

**Alerts:** `NoPrimary`, `MultiplePrimaries`, `PatroniNodeDown`, `EtcdMemberDown` ([rules](observability/prometheus/alerts.yml)).

**Backups:** continuous WAL archiving and manual full backups, keeping the last 2.

**Ansible:**

```bash
ansible-playbook ansible/health.yml
ansible-playbook ansible/switchover.yml
```

**CI:**

```mermaid
flowchart LR
    push["git push"] --> build["Build cluster from scratch"] --> kill["Kill leader under load"] --> check{"0 lost orders and at least 1000 acknowledged?"}
    check -->|yes| pass["Pass"]
    check -->|no| fail["Fail and print logs"]
```

## Repository layout

```
compose/        Docker Compose stack
config/         Patroni, HAProxy, PgBouncer, pgBackRest
app/            Orders API and schema
load/           k6 script
chaos/          Fault injection scripts
verify/         Bootstrap and lost-order check
observability/  Prometheus and Alertmanager
ansible/        Operational playbooks
runbooks/       Response steps
postmortems/    One per incident
docs/           Baseline
```

## Known limits

- One host: node and network failures are simulated, not data-center failures.
- Backups are not encrypted, and most internal traffic has no TLS.
- No alert yet for a missing sync standby or for WAL retained by slots.
- Alertmanager has no notification channel.
- No Grafana dashboards or central log collection.
- Full backups are not scheduled.

## License

[MIT](LICENSE)
