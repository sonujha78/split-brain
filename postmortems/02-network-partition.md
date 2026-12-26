# Incident 2: primary network partition

## Impact
- Leader pg1 disconnected from the network for about 60s under 50 orders/s.
- 2096 of 5843 requests failed (35.87%); k6 dropped 158 iterations.
- Acknowledged orders: 3747. Lost: 0.

## Timeline
- 16:07:13 pg1 isolated
- 16:07:31 pg1 no longer answering as primary
- 16:07:45 pg3 seen as primary
- 16:08:16 network healed; pg1 rejoined as replica

## Split brain check
No sample showed two primaries (sampled about every 3-4s through docker exec).

## Why
The isolated leader could not renew its leader lock in etcd, so Patroni stopped
it serving as primary before the lock expired and another node was promoted.

## Open question
Error rate was higher than in the crash test. Cause not yet verified;
check stale connections and pooler timeouts (Incident 6).
