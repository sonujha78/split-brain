# Runbook: accidental delete

1. Stop the job or user causing it. Note the time.
2. Do not restore over the live cluster.
3. Confirm a backup exists: `pgbackrest --stanza=main info`
4. Restore to a separate instance with `--type=time --target=<just before>`.
5. Start it with `archive_mode=off` so it cannot write to the backup repository.
6. Verify row counts, then copy the missing rows back.
7. Remove the temporary instance.

See `chaos/bad-delete-pitr.sh`.
