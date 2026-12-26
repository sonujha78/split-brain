# Incident 3: etcd quorum loss

## Impact (before fix)
- 2 of 3 etcd members stopped; all PostgreSQL nodes stayed up.
- Primary demoted itself about 22s later; writes returned errors. Reads kept working.
- Writes recovered about 23s after etcd was restored (delay not yet explained).

## Root cause
Without quorum the primary cannot renew its leader lock, so Patroni makes it
read-only to avoid split brain.

## Fix
Enabled Patroni `failsafe_mode`.

## Verification
Same test repeated: every write probe returned 201 and the timeline did not change.

## Trade-off
Failsafe keeps the primary only if it can reach all Patroni members.
It does not replace a healthy 3-node etcd cluster.
