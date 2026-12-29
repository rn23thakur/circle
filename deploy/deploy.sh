#!/usr/bin/env bash
# Runs on the server: updates the checkout, writes .env from AWS Parameter Store
# and restarts what changed. Usage: deploy.sh <commit>
set -euo pipefail

# In a function, so bash has read it all before git replaces this file
main() {
  local commit=$1
  # Systems Manager does not set these
  export HOME=${HOME:-/root} AWS_REGION=${AWS_REGION:-ap-south-1}
  cd "$(dirname "$0")/.."

  git fetch --quiet origin main
  git checkout --quiet --detach "$commit"
  chmod -R a+rX challenges nginx deploy

  # Parameters are named /circle/env/<NAME>
  local tmp
  tmp=$(mktemp .env.XXXXXX) # readable by its owner only
  aws ssm get-parameters-by-path --path /circle/env/ --with-decryption --output json |
    jq -r '.Parameters[] | "\(.Name | split("/") | last)=\(.Value)"' > "$tmp"
  grep -q '^DOMAIN=.' "$tmp" || { echo "No parameters found under /circle/env/" >&2; exit 1; }
  echo "IMAGE_TAG=$commit" >> "$tmp"
  mv "$tmp" .env

  ./scripts/setup-synapse.sh
  docker compose pull --quiet
  docker compose up -d --no-build --remove-orphans --wait synapse
  ./scripts/setup-bot.sh
  docker compose up -d --no-build --remove-orphans
  # These read mounted config files only when they start
  docker compose restart synapse sygnal fluffychat caddy

  docker image prune --all --force --filter "until=168h" > /dev/null
  docker compose ps
}

main "$@"
