# Incident 8: replica cannot rejoin

## Symptom
pg3 was `running` but not `streaming`, with more than 1 GB of lag.

## Evidence
`requested WAL segment ... has already been removed`

## Root cause
The WAL it needed was removed after its slot exceeded the limit.

## Fix
`patronictl reinit split-brain pg3` copied fresh data from the cluster.
Streaming with 0 lag after 4s (small lab database).
