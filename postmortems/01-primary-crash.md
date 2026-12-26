# Incident 1: primary crash under load

## Impact
- Primary killed (SIGKILL) during 50 orders/s.
- 1339 of 5825 requests failed (22.98%); k6 dropped 176 iterations.
- Estimated write outage: about 30s.
- Acknowledged orders: 4486. Lost: 0.

## Detection (measured in an earlier run, sampled every 5s)
- NoPrimary alert firing within about 16s.
- New primary visible after about 31s.

## Root cause
Injected fault. Failover waits for the leader key in etcd to expire (ttl 30s).

## Recovery
Patroni promoted a replica automatically. The old primary rejoined as a streaming replica.

## Lessons
- Zero loss here does not prove zero loss: replication is asynchronous.
- Clients saw errors during the whole election; they need safe retries.

## Follow-ups
- Test a lower ttl and compare outage against false failovers.
- Repeat with synchronous replication.
