#!/usr/bin/env bash
# Build and/or serve the FluffyChat web client (./fluffychat) on http://localhost:5181.
#   ./scripts/fluffychat.sh prepare one-time per fresh clone: downloads web deps (needs yq, curl, unzip)
#   ./scripts/fluffychat.sh build   release build (needs Flutter 3.50.3 at ~/.local/opt/flutter)
#   ./scripts/fluffychat.sh serve   serve build/web on :5181
#   ./scripts/fluffychat.sh         build, then serve
# Config lives in fluffychat/web/config.json (copied into every build).
set -euo pipefail
cd "$(dirname "$0")/../fluffychat"
export PATH="$HOME/.local/opt/flutter/bin:$HOME/.local/opt/bin:$PATH"

prepare() { ./scripts/prepare-web.sh; }
build() {
  flutter pub get
  flutter build web --dart-define=FLUTTER_WEB_CANVASKIT_URL=canvaskit/ --release
}
serve() {
  echo "FluffyChat on http://localhost:5181"
  cd build/web && exec python3 -m http.server 5181 --bind 127.0.0.1
}

case "${1:-all}" in
  prepare) prepare ;;
  build) build ;;
  serve) serve ;;
  all) build; serve ;;
  *) echo "usage: $0 [prepare|build|serve]"; exit 1 ;;
esac
