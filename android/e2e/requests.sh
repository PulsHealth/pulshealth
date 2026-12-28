#!/usr/bin/env bash
# Asks for data and answers, both ways, against a real website, database and
# upload server on this computer, without a phone: RealServerTest has the
# readings. Needs Docker, Node, Go and a JDK.
#
#   requests.sh CHECKOUT    (the repository at a commit whose server takes Android's records)
set -euo pipefail
checkout=$(realpath "$1") android=$(realpath "$(dirname "$0")/..") work=$(mktemp -d)
export NO_PROXY='*' WEB_BUSINESS_SECRET='made-up secret for one test, nothing else' PULS_TOKEN='made-up owner token'
site=http://127.0.0.1:3010 business=http://127.0.0.1:8090 owner=5ea4d000-0000-4000-8000-000000000001
image=$(grep -oE -m1 'timescale/timescaledb-ha:[A-Za-z0-9._-]+' "$checkout/server/docker-compose.yml")

pids=()
stop() {
  [ $? -eq 0 ] || tail -n 25 "$work"/*.log || true
  for pid in "${pids[@]}"; do kill -- "-$pid" 2> /dev/null || true; done
  docker rm -f requests-db requests-site > /dev/null 2>&1 || true
}
trap stop EXIT
# In a group of its own, so that what it starts stops with it.
background() { local log=$1; shift; setsid "$@" > "$work/$log.log" 2>&1 & pids+=($!); }

docker run -d --name requests-db --network host -e POSTGRES_PASSWORD=x "$image" -c port=55432 > /dev/null
for _ in $(seq 60); do docker exec requests-db pg_isready -q -h 127.0.0.1 -p 55432 -U postgres && break; sleep 1; done
docker run --rm --network host -v "$checkout/server/db/migrate.sh:/puls/migrate.sh:ro" -v "$checkout/server/db/migrations:/puls/migrations:ro" \
  -e PGHOST=127.0.0.1 -e PGPORT=55432 -e PGPASSWORD=x -e MIGRATIONS_DIR=/puls/migrations -e PULS_TIME_ZONE=UTC \
  -e GRAFANA_DB_PASSWORD=g -e API_DB_PASSWORD=a -e INGEST_DB_PASSWORD=i -e WEB_DB_PASSWORD=w -e BUSINESS_DB_PASSWORD=b \
  --entrypoint bash "$image" /puls/migrate.sh > "$work/migrate.log" 2>&1
sql() { docker exec -i -e PGPASSWORD=x requests-db psql -qAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55432 -U postgres; }

# The website speaks http only to a proxy that did the https, which this stands for.
cat > "$work/Caddyfile" <<CADDY
{
  admin off
  auto_https off
}
:3010 {
  reverse_proxy 127.0.0.1:3001 {
    header_up X-Forwarded-Proto https
    header_up Host app.pulshealth.com
  }
}
CADDY
docker run -d --name requests-site --network host -v "$work/Caddyfile:/etc/caddy/Caddyfile:ro" caddy:2 > /dev/null

cd "$checkout/web"
[ -d node_modules ] || npm ci --no-audit --no-fund > "$work/npm.log" 2>&1
web=(env WEB_ACCOUNTS=true WEB_PUBLIC_URL=https://app.pulshealth.com WEB_INGEST_URL=$business TRUST_PROXY_HEADERS=true WEB_BUSINESS=true
  DATABASE_URL=postgres://web_app:w@127.0.0.1:55432/postgres WEB_BUSINESS_DATABASE_URL=postgres://business_app:b@127.0.0.1:55432/postgres
  PULS_USER_ID=$owner PULS_TIME_ZONE=UTC NEXT_TELEMETRY_DISABLED=1 NODE_ENV=production)
[ -d .next/standalone ] || "${web[@]}" npm run build > "$work/build.log" 2>&1
background web "${web[@]}" PORT=3001 HOSTNAME=127.0.0.1 node .next/standalone/server.js
keys=$(node --no-warnings scripts/sample-business.mjs key | sed 's/^PULS_COLLECTION_KEYS=//')
cd "$checkout/server/ingest" && go build -o "$work/ingest" .
background ingest env DATABASE_URL=postgres://ingest:i@127.0.0.1:55432/postgres PULS_COLLECTION_KEYS="$keys" \
  PULS_PUBLIC_URL=$business LISTEN_ADDR=127.0.0.1:8090 "$work/ingest"
for address in $site/api/healthz $business/healthz; do
  curl -fsS -o /dev/null --noproxy '*' --retry 60 --retry-delay 1 --retry-all-errors "$address"
done

# Two people with accounts: one asks, the other answers.
cd "$checkout/web"
for name in asks answers; do
  user=$(cat /proc/sys/kernel/random/uuid) password='made-up password'
  echo "INSERT INTO users (id, name) VALUES ('$user', '$name')" | sql
  invite=$("${web[@]}" node scripts/invite.mjs --user "$user" --email "$name@example.com" | grep -o 'invite/[A-Za-z0-9_-]*')
  curl -fsS -o /dev/null --noproxy '*' -c "$work/$name.txt" -H 'Origin: https://app.pulshealth.com' \
    --data-urlencode "token=${invite#invite/}" --data-urlencode "password=$password" --data-urlencode "confirm=$password" $site/api/auth/invite
done
cookie() { awk '/puls-session/ { print $6 "=" $7 }' "$work/$1.txt"; }
node --no-warnings scripts/sample-business.mjs create --server $business --url https://app.pulshealth.com 2> "$work/business.log" | sql > /dev/null
invitation=$(grep -oE 'join/[A-Z0-9-]+' "$work/business.log" | head -1)

export PULS_TEST_SITE=$site PULS_TEST_BUSINESS=$business PULS_TEST_INVITATION=${invitation#join/}
export PULS_TEST_ASKS=$(cookie asks) PULS_TEST_ANSWERS=$(cookie answers) PULS_TEST_DATABASE=requests-db
cd "$android" && ./gradlew -q --console=plain :core:test --rerun --tests '*RealServerTest*' < /dev/null
echo passed
