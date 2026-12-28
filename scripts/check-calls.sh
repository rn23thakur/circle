#!/usr/bin/env bash
# Finds out why calls don't work while you share the app. Never shows keys.
set -uo pipefail
cd "$(dirname "$0")/.."

ok() { echo "OK       $1"; }
bad() { echo "PROBLEM  $1"; echo "         $2"; }

read_env() { sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\r\"'"; }
base64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

link=$(read_env PUBLIC_URL)
url=$(read_env LIVEKIT_CLOUD_URL)
key=$(read_env LIVEKIT_CLOUD_KEY)
secret=$(read_env LIVEKIT_CLOUD_SECRET)

if [ -z "$link" ]; then
  bad "You are not sharing" "Run: bash scripts/share.sh"
  exit 1
fi

# 1. The values in .env
missing=""
[ -n "$url" ] || missing+=" LIVEKIT_CLOUD_URL"
[ -n "$key" ] || missing+=" LIVEKIT_CLOUD_KEY"
[ -n "$secret" ] || missing+=" LIVEKIT_CLOUD_SECRET"
if [ -n "$missing" ]; then
  bad "Missing in .env:$missing" "Add them, then run: bash scripts/share.sh"
  exit 1
fi
if [[ ! "$url" =~ ^wss://[a-zA-Z0-9.-]+/?$ ]]; then
  bad "LIVEKIT_CLOUD_URL doesn't look right" "It must be like wss://your-project.livekit.cloud"
  exit 1
fi
ok ".env has all three LiveKit values"

# 2. Whether LiveKit accepts them
now=$(date +%s)
token=$(printf '{"alg":"HS256","typ":"JWT"}' | base64url).$(
  printf '{"iss":"%s","nbf":%d,"exp":%d,"video":{"roomList":true}}' "$key" $((now - 60)) $((now + 300)) | base64url
)
signature=$(printf '%s' "$token" | openssl dgst -sha256 -hmac "$secret" -binary | base64url)
status=$(curl -sS -m 20 -o /dev/null -w '%{http_code}' -X POST -H "Content-Type: application/json" \
  -H @<(echo "Authorization: Bearer $token.$signature") -d '{}' \
  "https://${url#wss://}/twirp/livekit.RoomService/ListRooms" 2> /dev/null)
case "$status" in
  200) ok "LiveKit accepts the key and secret" ;;
  401 | 403) bad "LiveKit refuses the key or secret" "Copy both again from the same project as the URL, then run: bash scripts/share.sh" ;;
  000) bad "LiveKit can't be reached" "Check LIVEKIT_CLOUD_URL and the internet connection" ;;
  *) bad "LiveKit answers with $status" "Check that LIVEKIT_CLOUD_URL is the one of your project" ;;
esac

# 3. Whether the running services have them. Only compares, prints nothing
for service in lk-jwt-service captions; do
  container=$(docker compose ps -q "$service")
  if [ -z "$container" ]; then
    bad "$service is not running" "See: docker compose logs $service"
    continue
  fi
  if docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$container" | grep -qxF "LIVEKIT_SECRET=$secret"; then
    ok "$service uses the LiveKit secret"
  else
    bad "$service still has old values" "Run: docker compose up -d"
  fi
done

# 4. Whether the app is told about calls
if [ ! -r synapse-data/homeserver.yaml ]; then
  bad "Synapse's settings can't be read" "Run this again with sudo in front"
elif grep -qF "url: '$link/livekit/jwt'" synapse-data/homeserver.yaml; then
  ok "Synapse offers calls through the link"
else
  bad "Synapse doesn't offer calls, so there is no call button" "Run: bash scripts/share.sh"
fi

echo
echo "Last messages of the call service:"
docker compose logs --no-log-prefix --tail 12 lk-jwt-service 2>&1 | cut -c1-300
