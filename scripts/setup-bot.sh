#!/usr/bin/env bash
# Creates the Circle bot's account on Synapse and saves its password in .env.
# Synapse must be running. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."

touch .env
password=$(sed -n 's/^CIRCLE_BOT_PASSWORD=//p' .env | tail -n 1 | tr -d "\r\"'")
if [ -z "$password" ]; then
  password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
  # .env may not end with a newline
  [ -z "$(tail -c 1 .env)" ] || echo >> .env
  echo "CIRCLE_BOT_PASSWORD=$password" >> .env
fi

docker compose exec -T synapse register_new_matrix_user \
  -c /data/homeserver.yaml -u circle-bot -p "$password" --no-admin --exists-ok \
  http://localhost:8008

if ! grep -Eq '^SARVAM_API_KEY=.+' .env; then
  echo "Now add your key to .env:  SARVAM_API_KEY=..."
fi
echo "Bot ready. Start it with: docker compose up -d --build circle-backend"
