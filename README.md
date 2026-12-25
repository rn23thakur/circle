# Circle

Group chat on [Matrix](https://matrix.org): a Circle-branded [FluffyChat](https://github.com/krille-chan/fluffychat) web client (in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server, both run with Docker.

## Get started

You need [Docker Desktop](https://www.docker.com/products/docker-desktop/) and Git. Flutter is not needed.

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
5. Open http://localhost:5181 and sign in.

The first build downloads Flutter and compiles the app, so it takes much longer than later starts.

On Windows, run these commands inside WSL.

## Working on the app

After changing anything in `fluffychat/`, rebuild it:

```bash
docker compose up -d --build fluffychat
```

There is no hot reload. Hard-refresh afterwards (Cmd+Shift+R, or Ctrl+Shift+R). If old assets still show, unregister the service worker in DevTools, then Application, then Service Workers.

`scripts/fluffychat.sh` builds with a locally installed Flutter instead, if you prefer (see the comments at its top).

**Customizing:**

| What | Where |
|---|---|
| App name, homeserver, theme color, welcome text | `fluffychat/web/config.json` |
| Landing page at `/landing/`, opened by the Website button | `fluffychat/web/landing/` |
| Subtitle and other UI strings | `fluffychat/lib/l10n/intl_en.arb` |
| Logo and icons | `fluffychat/assets/logo/`, `fluffychat/web/icons/`, `fluffychat/web/favicon.png` |
| Page title and PWA manifest | `fluffychat/web/index.html`, `fluffychat/web/manifest.json` |

## Everyday commands

| Task | Command |
|---|---|
| Start | `docker compose up -d` |
| Stop | `docker compose down` |
| App logs | `docker compose logs -f fluffychat` |
| After changing `.env` | `./scripts/setup-synapse.sh && docker compose restart synapse` |

Synapse runs at http://localhost:8008 (server name `circle.local`). Each developer has their own users and rooms.

## License

`fluffychat/` is a modified copy of FluffyChat, licensed under AGPL-3.0. If others use our version, its source must be available to them.

## Create a test user without Auth0

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```
