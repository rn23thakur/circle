#!/usr/bin/env bash
# A made-up family with five weeks of chat, to show the nudges with. Circle must be running.
#   ./scripts/demo.sh         makes it, or makes it afresh
#   ./scripts/demo.sh nudge   sends the family's nudges now
set -euo pipefail
cd "$(dirname "$0")/.."

read_env() {
  sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\r\"'"
}

if [ "${1:-}" = nudge ]; then
  docker compose exec -T circle-backend python seed_demo.py nudge
  exit
fi

touch .env
for name in DEMO_TOKEN DEMO_PASSWORD; do
  if [ -z "$(read_env $name)" ]; then
    # .env may not end with a newline
    [ -z "$(tail -c 1 .env)" ] || echo >> .env
    echo "$name=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" >> .env
    changed=1
  fi
done
# Tells Synapse about the token
if [ -n "${changed:-}" ]; then
  ./scripts/setup-synapse.sh
  docker compose restart synapse
fi
docker compose up -d --wait synapse
docker compose up -d circle-backend

password=$(read_env DEMO_PASSWORD)
for name in dadi meera kabir ravi; do
  docker compose exec -T synapse register_new_matrix_user -c /data/homeserver.yaml \
    -u "demo-$name" -p "$password" --no-admin --exists-ok http://localhost:8008 > /dev/null
done

docker compose exec -T circle-backend python seed_demo.py seed
echo
echo "Sign in from the ... menu (Login with Matrix-ID) as demo-meera (or demo-dadi, demo-kabir, demo-ravi), password: $password"
echo "Then send the nudges with: ./scripts/demo.sh nudge"
