#!/usr/bin/env bash
# Generates the Synapse config (first run only) and applies Circle's settings.
# Safe to re-run, e.g. after changing .env.
set -euo pipefail
cd "$(dirname "$0")/.."

config=synapse-data/homeserver.yaml
begin="# >>> circle settings >>>"
end="# <<< circle settings <<<"

if [ ! -f "$config" ]; then
  docker compose run --rm -e SYNAPSE_SERVER_NAME=circle.local -e SYNAPSE_REPORT_STATS=no synapse generate
fi

# LiveKit and its token service share this secret
if ! grep -qs '^LIVEKIT_SECRET=.' .env; then
  printf '\nLIVEKIT_SECRET=%s\n' "$(openssl rand -hex 32)" >> .env
fi

read_env() {
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\r\"'"
}
issuer=$(read_env OIDC_ISSUER)
client_id=$(read_env OIDC_CLIENT_ID)
client_secret=$(read_env OIDC_CLIENT_SECRET)
# Set by scripts/share.sh while others can use the app
public_url=$(read_env PUBLIC_URL)
cloud_url=$(read_env LIVEKIT_CLOUD_URL)

# Where browsers reach Synapse, the call token service and the app:
# - PUBLIC_URL: the temporary link, one address for everything
# - DOMAIN: a server with one subdomain per service, see docker-compose.prod.yml
# - PUBLIC_HOST: other devices over HTTPS, one port per service
# - none of them: this computer only
domain=$(read_env DOMAIN)
public_host=$(read_env PUBLIC_HOST)
if [ -n "$public_url" ]; then
  homeserver_url=$public_url
  rtc_url=${cloud_url:+$public_url/livekit/jwt}
  app_url=$public_url
elif [ -n "$domain" ]; then
  homeserver_url="https://matrix.$domain"
  rtc_url="https://rtc.$domain"
  app_url="https://$domain"
else
  scheme=http
  [ -z "$public_host" ] || scheme=https
  base="$scheme://${public_host:-localhost}"
  homeserver_url="$base:8008"
  rtc_url="$base:8090"
  app_url="$base:5181"
fi

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
sed "/^$begin\$/,/^$end\$/d" "$config" > "$tmp"
# the generated file has no final newline
[ -z "$(tail -c 1 "$tmp")" ] || echo >> "$tmp"
{
  echo "$begin"
  echo "public_baseurl: '$homeserver_url/'"
  # Profiles hold personal wishlists: show them only to people who share a group
  echo "require_auth_for_profile_requests: true"
  echo "limit_profile_requests_to_users_who_share_rooms: true"
  # The default (one message per 5 seconds after the first 10) holds up the bot in group battles
  echo "rc_message: {per_second: 2, burst_count: 30}"
  # Calls. FluffyChat reads this url as the token service (lk-jwt-service).
  echo "experimental_features: {msc4143_enabled: true}"
  # Without a url there is no call button: people with the link can't reach the
  # LiveKit server on this computer
  [ -z "$rtc_url" ] || echo "matrix_rtc: {transports: [{type: m.livekit, url: '$rtc_url'}]}"
  if [ -n "$public_url" ]; then
    # New people start in a group instead of an empty app
    echo "auto_join_rooms: ['#circle-testers:circle.local']"
    # Many testers can share one address, for example on a campus. Password
    # guessing is still limited per account.
    echo "rc_login: {address: {per_second: 0.5, burst_count: 40}}"
    echo "rc_registration: {per_second: 0.5, burst_count: 40}"
  fi
  # Lets the server remove a member from a call when their browser closes
  echo "max_event_delay_duration: 24h"
  if [ -n "$issuer" ] && [ -n "$client_id" ] && [ -n "$client_secret" ]; then
    cat <<YAML
oidc_providers:
  - idp_id: auth0
    idp_name: Auth0
    issuer: '$issuer'
    client_id: '$client_id'
    client_secret: '$client_secret'
    scopes: ['openid', 'profile', 'email']
    user_mapping_provider:
      config:
        display_name_template: '{{ user.name }}'
sso:
  client_whitelist:
    - 'http://localhost:5181/'
YAML
    [ "$app_url" = 'http://localhost:5181' ] || echo "    - '$app_url/'"
  fi
  echo "$end"
} >> "$tmp"
cat "$tmp" > "$config"

if [ -n "$issuer" ] && [ -n "$client_id" ] && [ -n "$client_secret" ]; then
  echo "Config ready, with Auth0 sign-in."
else
  echo "Config ready. Auth0 sign-in is off until .env has all three OIDC values."
fi
