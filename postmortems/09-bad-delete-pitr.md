# Incident 9: DELETE without WHERE

## Impact
All 22268 orders deleted. Replicas applied the delete too.

## Recovery
Point-in-time restore to a separate instance, then copied the missing rows back.
The live cluster was not rolled back, so 5 orders placed after the delete survived.

## Result
22273 orders after recovery (22268 restored + 5 new). Recovery took 15s.

## Lessons
- Replication is not a backup.
- Restoring to the side avoids losing newer writes.

## Limits
- 32MB lab database; large restores take much longer.
- The target time was recorded by the script. In a real incident it must be
  found from logs.
