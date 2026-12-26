#!/bin/sh
set -eu
umask 077
printf '"app" "%s"\n' "$APP_DB_PASSWORD" > /tmp/userlist.txt
exec /usr/sbin/pgbouncer /etc/pgbouncer/pgbouncer.ini
