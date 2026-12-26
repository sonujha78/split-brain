# Incident 5: synchronous standby stall

## Test
Froze the sync standby, then both replicas, with `docker pause`.

## Results
| Setting | Sync standby frozen | Both replicas frozen |
| --- | --- | --- |
| synchronous_mode | writes stalled about 30s, standby switched | stalled about 27s, then sync turned off and writes continued |
| + synchronous_mode_strict | writes stalled about 30s, standby switched | writes stayed blocked until replicas returned |

## Risk found
Without strict mode, about 30s of writes existed only on the primary.

## Decision
Enabled `synchronous_mode_strict`: for payments, refusing a write is better than
accepting one that can be lost.

## Follow-ups
- Alert when no synchronous standby is connected.
- Clients must retry with the same `client_ref`.
