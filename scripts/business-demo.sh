#!/usr/bin/env bash
# PulsHealth for businesses on your own machine, with made-up businesses and
# people: the public page, the waitlist and its approval, and what an approved
# business sees. Needs only Docker. Nothing touches a real server or .env, and
# Ctrl+C deletes all of it. See docs/business.md, "Try it".
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
name=puls-business-demo
port=${DEMO_PORT:-4000}
# The same images the stack and the viewer are built from.
db_image=${DB_IMAGE:-$(sed -n 's/^x-db-image: &db-image //p' "$root/server/docker-compose.yml")}
node_image=${NODE_IMAGE:-$(sed -n 's/^FROM \(node:[^ ]*\) AS deps$/\1/p' "$root/web/Dockerfile")}

cleanup() {
  docker rm -f "$name" "$name-db" >/dev/null 2>&1 || true
  docker network rm "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM
cleanup

echo "Starting a throwaway database…"
docker network create "$name" >/dev/null
docker run -d --name "$name-db" --network "$name" -e POSTGRES_PASSWORD=demo "$db_image" >/dev/null
for _ in $(seq 60); do
  # Over TCP: the image's first, socket-only start is not the real one.
  docker exec "$name-db" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break
  sleep 1
done
docker run --rm --network "$name" \
  -v "$root/server/db/migrate.sh:/puls/migrate.sh:ro" -v "$root/server/db/migrations:/puls/migrations:ro" \
  -e PGHOST="$name-db" -e PGPASSWORD=demo -e MIGRATIONS_DIR=/puls/migrations -e PGOPTIONS="-c client_min_messages=warning" \
  -e GRAFANA_DB_PASSWORD=demo -e API_DB_PASSWORD=demo -e INGEST_DB_PASSWORD=demo -e WEB_DB_PASSWORD=demo -e BUSINESS_DB_PASSWORD=demo \
  -e PULS_TIME_ZONE="${PULS_TIME_ZONE:-UTC}" --entrypoint bash "$db_image" /puls/migrate.sh | tail -1

echo "Installing the viewer (a minute or two)…"
# Behind a proxy with its own certificate, set NODE_EXTRA_CA_CERTS as for any
# Node program; the container needs it too.
ca=()
if [ -n "${NODE_EXTRA_CA_CERTS:-}" ]; then ca=(-v "$NODE_EXTRA_CA_CERTS:/ca.crt:ro" -e NODE_EXTRA_CA_CERTS=/ca.crt); fi
# A copy inside the container: nothing is written to this checkout.
docker create --init --name "$name" --network "$name" -p "127.0.0.1:$port:$port" -p "127.0.0.1:$((port + 3)):$((port + 3))" -e WEB_STRIPE_KEY="${WEB_STRIPE_KEY:-}" -w /app \
  -e ADMIN_DATABASE_URL="postgres://postgres:demo@$name-db:5432/postgres" -e NPM_CONFIG_UPDATE_NOTIFIER=false -e WEB_DB_PASSWORD=demo -e BUSINESS_DB_PASSWORD=demo -e DEMO_PORT="$port" \
  ${ca[@]+"${ca[@]}"} \
  "$node_image" sh -c 'npm ci --no-audit --no-fund --loglevel=error && exec node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON scripts/business-demo.mjs' >/dev/null
# A Mac's tar adds file attributes that Docker refuses; GNU tar has no such option.
mac_tar=()
[ "$(uname)" = Darwin ] && mac_tar=(--no-xattrs --no-mac-metadata)
tar ${mac_tar[@]+"${mac_tar[@]}"} -C "$root/web" --exclude=./node_modules --exclude=./.next -cf - . | docker cp - "$name:/app"
docker start -a "$name"
