# Circle

Group chat on [Matrix](https://matrix.org): a React app, a [FluffyChat](https://github.com/krille-chan/fluffychat) web client (Circle-branded, in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server. Synapse and the React app run with Docker; FluffyChat is built with Flutter.

## Get started

You need [Docker Desktop](https://www.docker.com/products/docker-desktop/) and Git. Node and pnpm are not needed.

1. Clone the repo and open its folder.
2. Create your `.env` file, and fill in the three Auth0 values (ask a teammate for them):
   ```bash
   cp .env.example .env
   ```
3. Set up Synapse (first time only):
   ```bash
   ./scripts/setup-synapse.sh
   ```
4. Start everything:
   ```bash
   docker compose up -d --build
   ```
5. Open http://localhost:5180 and sign in. The first start takes a minute while dependencies install.
6. (Optional) Set up the FluffyChat client, see below.

On Windows, run these commands inside WSL.

## FluffyChat web client

The Circle-branded FluffyChat v2.12.0 lives in `fluffychat/` and runs at http://localhost:5181. It uses the same Synapse and Auth0 sign-in. Run `./scripts/setup-synapse.sh && docker compose restart synapse` first so Synapse allows `http://localhost:5181/` for SSO.

**One-time setup** (Linux or macOS, needs `git`, `curl`, `unzip`):

```bash
# yq (used by FluffyChat's web prep script)
mkdir -p ~/.local/opt/bin
curl -fsSL -o ~/.local/opt/bin/yq https://github.com/mikefarah/yq/releases/download/v4.40.5/yq_linux_amd64
chmod +x ~/.local/opt/bin/yq
```

```bash
# Flutter 3.50.3 (the version FluffyChat pins in fluffychat/.fvmrc)
git clone --depth 1 --branch 3.50.3 https://github.com/flutter/flutter.git ~/.local/opt/flutter
~/.local/opt/flutter/bin/flutter precache --web
```

```bash
# Download web dependencies (vodozemac, native_imaging, LiveKit workers)
./scripts/fluffychat.sh prepare
```

On macOS, use the matching `yq` binary (`yq_darwin_arm64` or `yq_darwin_amd64`).

**Build and serve:**

| Task | Command |
|---|---|
| Build and serve | `./scripts/fluffychat.sh` |
| Build only | `./scripts/fluffychat.sh build` |
| Serve only (after a build) | `./scripts/fluffychat.sh serve` |

Then open http://localhost:5181. A build takes about 90 seconds and there is no hot reload, so rebuild after each change and hard-refresh (Ctrl+Shift+R). If old assets still show, unregister the service worker in DevTools, then Application, then Service Workers.

**Customizing:**

| What | Where |
|---|---|
| App name, homeserver, theme color, welcome text | `fluffychat/web/config.json` |
| Subtitle and other UI strings | `fluffychat/lib/l10n/intl_en.arb` |
| Logo and icons | `fluffychat/assets/logo/`, `fluffychat/web/icons/`, `fluffychat/web/favicon.png` |
| Page title and PWA manifest | `fluffychat/web/index.html`, `fluffychat/web/manifest.json` |

## Everyday commands

| Task | Command |
|---|---|
| Start | `docker compose up -d` |
| Stop | `docker compose down` |
| Frontend logs | `docker compose logs -f web` |
| After changing `.env` | `./scripts/setup-synapse.sh && docker compose restart synapse` |
| After changing dependencies | `docker compose restart web` |
| Add a package | `docker compose exec web pnpm add <name>` |

Code changes in `web/src` reload in the browser automatically.

Synapse runs at http://localhost:8008 (server name `circle.local`). Each developer has their own users and rooms.

## Create a test user without Auth0

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```
