#!/usr/bin/env bash
# Puts a copy of the PulsHealth server's website in front of a running stack, for
# `run.py signin requests collect`: accounts on, one made-up account and one
# made-up business, and https under the real names, which only the emulator
# resolves to this computer. Needs Node 24.
#
#   website.sh SERVER_DIR OUT_DIR    (the stack's server/; OUT_DIR gets ca.crt and invitation.txt)
set -euo pipefail
server=$1 out=$2
email=person@example.com password='made-up password'
site=app.pulshealth.com sync=sync.pulshealth.com
business() { node --no-warnings "$server/../web/scripts/sample-business.mjs" "$@"; }
WEB_BUSINESS_SECRET=$(openssl rand -hex 32)
export WEB_BUSINESS_SECRET

cat >> "$server/.env" <<ENV

WEB_ACCOUNTS=true
WEB_DATABASE_URL=postgres://web_app:\${WEB_DB_PASSWORD}@db:5432/postgres?sslmode=disable
WEB_PUBLIC_URL=https://$site
WEB_INGEST_URL=https://$sync
TRUST_PROXY_HEADERS=true
BUSINESS_DB_PASSWORD=$(openssl rand -hex 16)
WEB_BUSINESS=true
WEB_BUSINESS_DATABASE_URL=postgres://business_app:\${BUSINESS_DB_PASSWORD}@db:5432/postgres?sslmode=disable
WEB_BUSINESS_SECRET=$WEB_BUSINESS_SECRET
$(business key)
ENV
compose() {
  docker compose --project-directory "$server" -f "$server/docker-compose.yml" -f "$server/compose.build.yml" "$@"
}
compose up -d --wait web ingest api

mkdir -p "$out"
cat > "$out/Caddyfile" <<CADDY
{
  skip_install_trust
  # All that the emulator reaches. GitHub's machines sometimes use 443 on another address.
  default_bind 127.0.0.1
}
$site {
  tls internal
  reverse_proxy 127.0.0.1:3001
}
$sync {
  tls internal
  reverse_proxy 127.0.0.1:8080
}
CADDY
# GitHub's machine can still hold the port for a moment.
docker run -d --name website --restart on-failure --network host -v "$(realpath "$out/Caddyfile"):/etc/caddy/Caddyfile:ro" caddy:2 > /dev/null
for _ in $(seq 30); do
  docker cp website:/data/caddy/pki/authorities/local/root.crt "$out/ca.crt" 2> /dev/null && break
  sleep 1
done
local_curl() {
  curl -sS --fail-with-body --noproxy '*' --cacert "$out/ca.crt" --retry 10 --retry-all-errors \
    --resolve "$site:443:127.0.0.1" --resolve "$sync:443:127.0.0.1" "$@"
}
local_curl "https://$sync/healthz" > /dev/null

# The invitation a person would get, opened and answered.
user=$(sed -n 's/^PULS_USER_ID=//p' "$server/.env" | tail -1)
invite=$(compose exec -T web node scripts/invite.mjs --user "${user:-5ea4d000-0000-4000-8000-000000000001}" --email "$email" |
  grep -o "https://$site/invite/[A-Za-z0-9_-]*")
local_curl -o /dev/null -w 'account: %{http_code} %{redirect_url}\n' -H "Origin: https://$site" \
  --data-urlencode "token=${invite##*/}" --data-urlencode "password=$password" --data-urlencode "confirm=$password" \
  "https://$site/api/auth/invite" | tee "$out/account.txt"
grep -q 'notice=welcome' "$out/account.txt"

# The business sends to the same server, as anyone's own would be.
business create --server "https://$sync" --url "https://$site" 2> "$out/business.txt" |
  compose exec -T db psql -qAt -v ON_ERROR_STOP=1 -U postgres > /dev/null
grep -oE -m1 'join/[A-Z0-9-]+' "$out/business.txt" | cut -d/ -f2 > "$out/invitation.txt"

# The emulator asks this computer for names. 10.0.2.2 is this computer, seen from there.
echo "10.0.2.2 $site $sync" | sudo tee -a /etc/hosts > /dev/null
