#!/usr/bin/env bash
# Lets others use the app on this computer through a temporary public link.
#   ./scripts/share.sh         start. While it runs: restart the services, same link
#   ./scripts/share.sh stop    close the link and go back to normal
# The link works while this computer is on. Every new start gives a new link.
set -euo pipefail
cd "$(dirname "$0")/.."

compose() { docker compose --profile share "$@"; }

read_env() {
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\r\"'"
}

set_env() {
  local tmp
  touch .env
  tmp=$(mktemp)
  sed "/^$1=/d" .env > "$tmp"
  # .env may not end with a newline
  [ -z "$(tail -c 1 "$tmp")" ] || echo >> "$tmp"
  echo "$1=$2" >> "$tmp"
  cat "$tmp" > .env # keeps the permissions of the file
  rm -f "$tmp"
}

apply() {
  if ! bash scripts/setup-synapse.sh > /dev/null; then
    echo "Could not change Synapse's settings. Try again with sudo in front." >&2
    exit 1
  fi
  docker compose up -d
  docker compose restart synapse fluffychat # both read their settings only at the start
  for _ in $(seq 60); do
    curl -fsS -m 3 http://localhost:8008/health > /dev/null 2>&1 && return
    sleep 1
  done
  echo "Synapse did not start. See: docker compose logs synapse" >&2
  exit 1
}

# Where sign-in through the link goes first. It must not be this computer
sign_in_address() {
  curl -sS -m 10 -o /dev/null -w '%{redirect_url}' \
    "$1/_matrix/client/v3/login/sso/redirect?redirectUrl=$1/auth.html" 2> /dev/null | cut -d'?' -f1
}

find_link() {
  compose logs --no-log-prefix tunnel 2> /dev/null |
    grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | grep -v '^https://api\.' | tail -n 1 || true
}

# The group which new people join by themselves. The bot makes it, so it has the bot too.
# Runs inside the Synapse container, which has Python.
make_testers_group() {
  BOT_PASSWORD=$(read_env CIRCLE_BOT_PASSWORD) docker compose exec -T -e BOT_PASSWORD synapse python3 - <<'PYTHON' ||
import json, os, urllib.error, urllib.parse, urllib.request

ALIAS = "#circle-testers:circle.local"
# Members may use these too, as in groups made in the app (new_group.dart)
FOR_EVERYONE = ["org.matrix.msc3401.call.member", "local.circle.relationship", "local.circle.relationship_type"]
token = None


def call(method, path, body=None):
    request = urllib.request.Request(
        "http://localhost:8008/_matrix/client/v3" + path,
        None if body is None else json.dumps(body).encode(),
        {"Authorization": f"Bearer {token}"} if token else {},
        method=method,
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)


token = call("POST", "/login", {
    "type": "m.login.password",
    "identifier": {"type": "m.id.user", "user": "circle-bot"},
    "password": os.environ["BOT_PASSWORD"],
})["access_token"]
try:
    try:
        room = call("GET", "/directory/room/" + urllib.parse.quote(ALIAS, safe=""))["room_id"]
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        room = call("POST", "/createRoom", {
            "name": "Circle testers",
            "topic": "Try Circle and tell us what you think. "
                     "Everyone with the link can read this group.",
            "preset": "public_chat",
            "room_alias_name": "circle-testers",
        })["room_id"]
    path = f"/rooms/{urllib.parse.quote(room, safe='')}/state/m.room.power_levels"
    levels = call("GET", path)
    events = levels.setdefault("events", {})
    if any(events.get(kind) != 0 for kind in FOR_EVERYONE):
        events.update(dict.fromkeys(FOR_EVERYONE, 0))
        call("PUT", path, levels)
finally:
    call("POST", "/logout", {})
PYTHON
    echo "Could not prepare the testers' group. Is the bot set up? Run ./scripts/setup-bot.sh and start again." >&2
}

case "${1:-start}" in
  stop)
    compose rm --stop --force tunnel
    set_env PUBLIC_URL ""
    apply
    echo "The link is closed. The app works on this computer only: http://localhost:5181"
    ;;
  start)
    if [ -z "$(compose ps --status running --quiet tunnel)" ]; then
      compose rm --force tunnel > /dev/null 2>&1 || true # its log has the old link
      compose up -d tunnel
    fi
    link=""
    for _ in $(seq 40); do
      link=$(find_link)
      [ -z "$link" ] || break
      sleep 1
    done
    if [ -z "$link" ]; then
      echo "No link yet. See: docker compose --profile share logs tunnel" >&2
      echo "If it can't connect, this network may block port 7844. Try a phone hotspot." >&2
      exit 1
    fi
    # Always, even with the same link: the services read their settings only when they start
    set_env PUBLIC_URL "$link"
    apply
    make_testers_group

    works=no
    for _ in $(seq 30); do
      if curl -fsS -m 5 "$link/_matrix/client/versions" > /dev/null 2>&1; then
        works=yes
        break
      fi
      sleep 2
    done

    echo
    echo "Link for testers:  $link"
    [ "$works" = yes ] || echo "It doesn't answer yet. New links can take a few minutes, so open it in a browser to check."
    if [ -n "$(read_env OIDC_ISSUER)" ]; then
      address=$(sign_in_address "$link")
      case "$address" in
        http://localhost:8008/*)
          echo "PROBLEM: sign-in still goes to $address"
          echo "Synapse still uses its old address. Check public_baseurl in synapse-data/homeserver.yaml."
          ;;
        ?*) echo "Sign-in goes to:   $address" ;;
      esac
      echo
      echo "Before you send it, add this in Auth0 (your application > Settings > Allowed Callback URLs) and save:"
      echo "  $link/_synapse/client/oidc/callback"
    else
      echo
      echo "Without Auth0, make an account for each tester:"
      echo "  docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008"
    fi
    if [ -z "$(read_env LIVEKIT_CLOUD_URL)" ]; then
      echo
      echo "Calls are off while you share. To turn them on, add the LIVEKIT_CLOUD values to .env"
      echo "(see .env.example), then stop and start sharing."
    fi
    echo
    echo "Keep this computer on. To close the link:  ./scripts/share.sh stop"
    ;;
  *)
    echo "Use: ./scripts/share.sh [stop]" >&2
    exit 1
    ;;
esac
