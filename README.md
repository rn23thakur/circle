# Circle

Group chat on [Matrix](https://matrix.org): a React app and a local [Synapse](https://github.com/element-hq/synapse) server, both run with Docker.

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

On Windows, run these commands inside WSL.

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
