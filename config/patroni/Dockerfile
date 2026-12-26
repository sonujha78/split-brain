FROM postgres:16-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3-venv curl pgbackrest \
 && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv /opt/patroni \
 && /opt/patroni/bin/pip install --no-cache-dir "patroni[etcd3]==4.0.4" "psycopg[binary]==3.2.3" \
 && install -d -o postgres -g postgres -m 0700 /var/lib/postgresql/patroni

USER postgres
ENTRYPOINT ["/opt/patroni/bin/patroni"]
CMD ["/etc/patroni.yml"]
