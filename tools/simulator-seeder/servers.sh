#!/bin/bash
# Demo servers for a simulator: up to nine, each with its own empty database.
#   servers.sh up 3       start databases 1 to 3 (127.0.0.1:55441...) and wait
#   servers.sh serve 3    run ingest 1 to 3 on 127.0.0.1:4101... until Ctrl-C
#   servers.sh rows 3     what each server was sent and holds, per user and type
#   servers.sh down 3     delete the databases, and the network with the last one
# FIRST=4 before any of them starts at server 4, beside others already running.
# The server code and schema are this checkout's, or REPO's. Needs Docker and Go.
# Everything listens on this computer only, and every password is made up.
set -euo pipefail
cmd=${1:-help}
count=${2:-1}
first=${FIRST:-1}
last=$((first + count - 1))
if [ "$first" -lt 1 ] || [ "$count" -lt 1 ] || [ "$last" -gt 9 ]; then echo "servers go from 1 to 9" >&2; exit 1; fi
here=$(cd "$(dirname "$0")" && pwd)
net=puls-demo
REPO=${REPO:-$(cd "$here/../.." && pwd)}
[ -d "$REPO/server/ingest" ] || { echo "REPO is not a PulsHealth checkout: $REPO" >&2; exit 1; }
image=$(sed -n 's/^x-db-image: &db-image //p' "$REPO/server/docker-compose.yml")
db() { echo "puls-demo-db$1"; }
case $cmd in
up)
  docker network inspect "$net" >/dev/null 2>&1 || docker network create "$net" >/dev/null
  for k in $(seq "$first" "$last"); do
    n=$(db "$k")
    docker run --pull never -d --name "$n" --network "$net" -p "127.0.0.1:5544$k:5432" \
      -e POSTGRES_PASSWORD=demo "$image" >/dev/null
    for _ in $(seq 60); do
      docker exec "$n" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break
      sleep 1
    done
    docker run --pull never --rm --network "$net" -v "$REPO/server/db:/puls:ro" -e PGHOST="$n" -e PGPASSWORD=demo \
      -e MIGRATIONS_DIR=/puls/migrations -e PGOPTIONS="-c client_min_messages=warning" -e PULS_TIME_ZONE=UTC \
      -e GRAFANA_DB_PASSWORD=demo -e API_DB_PASSWORD=demo -e INGEST_DB_PASSWORD=demo -e WEB_DB_PASSWORD=demo \
      -e BUSINESS_DB_PASSWORD=demo --entrypoint bash "$image" /puls/migrate.sh | tail -1
  done
  ;;
serve)
  mkdir -p "$here/build"
  (cd "$REPO/server/ingest" && go build -o "$here/build/ingest" .)
  export PULS_TOKEN=demo-token-made-up-0123456789abcdef PULS_ALLOW_SHARED_TOKEN=true
  trap 'kill $(jobs -p) 2>/dev/null' EXIT
  pids=""
  for k in $(seq "$first" "$last"); do
    DATABASE_URL="postgres://ingest:demo@127.0.0.1:5544$k/postgres?sslmode=disable" LISTEN_ADDR="127.0.0.1:410$k" \
      "$here/build/ingest" >"$here/build/ingest-$k.log" 2>&1 &
    pids="$pids $k:$!"
  done
  sleep 2
  for p in $pids; do
    kill -0 "${p#*:}" 2>/dev/null && continue
    echo "server ${p%%:*} did not start:" >&2
    tail -3 "$here/build/ingest-${p%%:*}.log" >&2
    exit 1
  done
  echo "listening on 127.0.0.1:410$first to 410$last"
  wait
  ;;
rows)
  for k in $(seq "$first" "$last"); do
    echo "server $k"
    docker exec "$(db "$k")" psql -U postgres -AtF'  ' -c "
      SELECT 'holds', left(q.user_id::text,8), replace(t.identifier,'HKQuantityTypeIdentifier',''), count(*)||' rows', count(DISTINCT q.start_ts)||' times', 'values '||string_agg(round(q.value::numeric,2)::text, ' ' ORDER BY q.start_ts)
        FROM quantity_samples q JOIN sample_types t USING (type_id) GROUP BY q.user_id, t.identifier
      UNION ALL SELECT 'sent', left(user_id::text,8), replace(type_identifier,'HKQuantityTypeIdentifier',''), sum(sample_count)||' samples', count(*)||' batches', 'last '||to_char(max(received_at),'HH24:MI:SS')
        FROM batches GROUP BY user_id, type_identifier
      UNION ALL SELECT 'rejected', '', '', count(*)::text, '', '' FROM ingest_rejections ORDER BY 1,2,3"
  done
  ;;
down)
  for k in $(seq "$first" "$last"); do docker rm -f -v "$(db "$k")" >/dev/null; done
  docker network rm "$net" >/dev/null 2>&1 || true   # still used by other demo servers
  ;;
*) sed -n 2,9p "$0" ;;
esac
