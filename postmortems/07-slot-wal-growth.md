# Incident 7: inactive replication slot retains WAL

## Impact
One replica stopped for about a minute under bulk writes: pg_wal grew from
305M to 1.1G, with 955 MB retained by its slot.

## Fix
`max_slot_wal_keep_size = 512MB`. Repeating the test, the slot was marked
`lost` and pg_wal did not grow (753M).

## Trade-off
The disk is protected, but a replica that falls too far behind must be rebuilt.

## Follow-up
Add an alert on retained WAL per slot (not implemented yet).
