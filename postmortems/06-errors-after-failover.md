# Incident 6: errors continue after failover

## Symptom
A new primary was ready, but writes still failed.

## Evidence
| Measure | Before | After |
| --- | --- | --- |
| New primary to first successful write | 18s | 1s |
| Leader killed to first successful write | 49s | 25s |

PgBouncer logged `server login has been failing ... (server_login_retry)`.

## Root cause
PgBouncer cached the failed login and waited `server_login_retry`
(default 15s) before trying again, returning the cached error meanwhile.

## Fix
`server_login_retry = 1` and `server_connect_timeout = 2`.

## Trade-off
PgBouncer now retries a down database more often.

## Limits
One run each; election time itself varied between runs (31s and 24s).
