# Incident 4: replica lag followed by primary crash

## Test
Both replicas isolated for 15s under 50 orders/s, then the primary was killed.
The failover lag limit was raised to 100MB to expose the worst case.

## Results
| Mode | Acknowledged | Lost | Failed requests |
| --- | --- | --- | --- |
| Asynchronous | 3747 | 761 | 35.65% |
| Synchronous | 3460 | 0 | 40.53% |

## Root cause
With asynchronous replication the primary confirms commits before replicas have
them. A lagging replica was promoted and the old primary was rewound to match it.

## Fix
Enabled Patroni `synchronous_mode`.

## Limits
- One run per mode.
- Without `synchronous_mode_strict`, Patroni can turn synchronous replication off
  when no standby is available, so writes then rely on the primary alone.
