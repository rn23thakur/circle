#!/usr/bin/env bash
# Prepares the app, the challenge screens and the quiz in ten languages, with Sarvam.
# Run it before deploying, and again after adding new texts. Then rebuild the app.
#   ./scripts/make-languages.sh              everything that is missing
#   ./scripts/make-languages.sh quiz --questions 80
# See circle-backend/tools/make_languages.py.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -z "$(sed -n 's/^SARVAM_API_KEY=//p' .env 2> /dev/null)" ]; then
  echo "Add SARVAM_API_KEY to .env first." >&2
  exit 1
fi

# The files belong to whoever owns the folder, also with sudo
owner=$(stat -c '%u:%g' .)
docker compose build --quiet circle-backend
exec docker compose run --rm --no-deps --user "$owner" -e PYTHONDONTWRITEBYTECODE=1 \
  -v "$PWD:/repo" -w /repo/circle-backend circle-backend python -m tools.make_languages "$@"
