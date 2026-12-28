#!/usr/bin/env bash
# Run on your computer: copies the server's settings into AWS Parameter Store.
# Secrets come from your local .env. Safe to re-run.
# Usage: deploy/push-secrets.sh <domain> <server-ip>
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -eq 2 ] || { echo "Usage: $0 <domain> <server-ip>" >&2; exit 1; }
export AWS_PROFILE=${AWS_PROFILE:-personal} AWS_REGION=${AWS_REGION:-ap-south-1} AWS_PAGER=""

read_env() {
  sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\r\"'"
}

tmp=$(mktemp) # readable by its owner only
trap 'rm -f "$tmp"' EXIT

# put NAME VALUE. The value goes through a file, to stay out of the process list
put() {
  if [ -z "$2" ]; then
    echo "skipped $1 (empty)"
    return
  fi
  printf '%s' "$2" > "$tmp"
  aws ssm put-parameter --name "/circle/env/$1" --type SecureString \
    --value "file://$tmp" --overwrite > /dev/null
  echo "saved $1"
}

# Made once for the server, then left alone: changing them breaks the bot's login
generate() {
  if aws ssm get-parameter --name "/circle/env/$1" > /dev/null 2>&1; then
    echo "kept $1"
  else
    put "$1" "$(openssl rand -hex 32)"
  fi
}

for name in OIDC_ISSUER OIDC_CLIENT_ID OIDC_CLIENT_SECRET SARVAM_API_KEY; do
  put "$name" "$(read_env "$name")"
done
generate LIVEKIT_SECRET
generate CIRCLE_BOT_PASSWORD
put DOMAIN "$1"
put LIVEKIT_NODE_IP "$2"
put LIVEKIT_BIND_IP 0.0.0.0
put COMPOSE_FILE docker-compose.yml:docker-compose.prod.yml
