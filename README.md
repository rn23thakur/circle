# Circle

Group chat on [Matrix](https://matrix.org): a Circle-branded [FluffyChat](https://github.com/krille-chan/fluffychat) web client (in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server, both run with Docker.

It has group chat with voice notes, wishlists, and challenges that members play inside a group, share with other groups, or play against them.

| Folder | What is in it |
|---|---|
| `fluffychat/` | The web app (Flutter). Our own features are in `fluffychat/lib/circle/` |
| `circle-backend/` | The Circle bot (Python), which uses Sarvam AI |
| `challenges/` | Challenge screens (HTML and JavaScript) |
| `design/` | Logo, colours, motion and icons |
| `nginx/` | Web server settings for the app |
| `scripts/` | Setup scripts |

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
6. To play challenges, also set up the [Circle bot](#circle-bot-circle-backend).

The first build downloads Flutter and compiles the app, so it takes much longer than later starts.

On Windows, run these commands inside WSL.

## Working on the app

After changing anything in `fluffychat/`, rebuild it:

```bash
docker compose up -d --build fluffychat
```

There is no hot reload. Refresh the page afterwards. If you still see the old version, open DevTools (F12), right-click the browser's refresh button and choose **Empty Cache and Hard Reload**.

`scripts/fluffychat.sh` builds with a locally installed Flutter instead, if you prefer (see the comments at its top).

**Customizing:**

| What | Where |
|---|---|
| App name, homeserver, theme color, welcome text | `fluffychat/web/config.json` |
| Landing page at `/landing/`, opened by the Website button | `fluffychat/web/landing/` |
| Subtitle and other UI strings | `fluffychat/lib/l10n/intl_en.arb` |
| Logo and icons | `fluffychat/assets/logo/`, `fluffychat/web/icons/`, `fluffychat/web/favicon.png` |
| Page title and PWA manifest | `fluffychat/web/index.html`, `fluffychat/web/manifest.json` |

**Look and feel:** Circle is a desktop web app first, so pages should use the whole window. Use icons, not emojis.

| Need | Use |
|---|---|
| Two columns that stack on narrow windows | `SideBySide` or `SectionColumns` in `fluffychat/lib/circle/widgets/desktop_columns.dart` |
| A grid of cards | `TileGrid` and `TileCard` in `tile_grid.dart`, same folder |
| Loading ring and card animations | `CircleLoader` and `Appear` in `circle_motion.dart`, same folder |
| Icons | `design/icons/ui/` |

## Challenges section

The **Challenges** button (trophy icon) in the app lists the screens in `challenges/`. Each one is a small web page in its own folder. Add or edit one and refresh the browser: there is nothing to rebuild. See [challenges/README.md](challenges/README.md).

The section itself (list, group picker, connection to Matrix) is in `fluffychat/lib/circle/challenges/`, and changes there do need a rebuild. It works in the web app only for now.

What happens on a challenge screen stays there: attempts, scores and notices don't show in the group chat. The chat gets a message in two cases, and both have a button that opens the challenge:

- The bot announces a new challenge.
- A member shares a challenge. The **Share** button works for any of their unencrypted groups, and the first person who opens it there starts the same challenge for that group.

## Wishlists

Open **Wishlists** (gift icon) on the left, or **Wishlist** in a chat's menu. A wish has a description, and optionally a product link, a photo and a document.

| Wishlist | Who can add | Who can see it | Where it is stored |
|---|---|---|---|
| Group | Every member | The group's members | One `circle.wishlist.item` event per wish, in the group's room |
| Personal | Only its owner | People who share a group with the owner | The `circle.wishlist` field of the owner's Matrix profile |

The visibility of personal wishlists depends on two settings that `scripts/setup-synapse.sh` adds. See [Updating an older setup](#updating-an-older-setup).

The code is in `fluffychat/lib/circle/wishlist/`.

## Circle bot (circle-backend)

`circle-backend/` is a small Python service that joins groups as `@circle-bot:circle.local`. It uses Sarvam AI to write a tongue twister, say it aloud and score members' voice notes. One Sarvam key covers everyone who plays.

1. Add your key to `.env`: `SARVAM_API_KEY=...`
2. With Synapse running, create the bot's account (first time only):
   ```bash
   ./scripts/setup-bot.sh
   ```
3. Start it:
   ```bash
   docker compose up -d --build circle-backend
   ```
4. In the app, invite `@circle-bot:circle.local` to an unencrypted group.

Then play from **Challenges**. There are no chat commands. Each challenge lasts 24 hours, and each member gets 5 tries. Recordings made on the challenge screen are sent to Sarvam AI. Ordinary voice notes in the chat are not.

Logs: `docker compose logs -f circle-backend`

### Group battles

Up to 10 groups can compete on the same tongue twister. One group starts a battle and shares its 6-character code, and the others join with it. The bot must be in every group.

- A group's score is the average of its 3 best players. If a competing group has fewer than 3 members, fewer players count for everyone. Missing players count as 0.
- A person can play for only one group in a battle.
- The battle ends 24 hours after it started, also for groups that joined later. The result then shows on every group's challenge screen.
- Other groups see a group's name, its score and how many of its players have played. They don't see its members or voice notes.

### Tests

With Python 3.13, from `circle-backend/`:

```bash
pip install -r requirements.txt pytest
python -m pytest
```

## Everyday commands

| Task | Command |
|---|---|
| Start | `docker compose up -d` |
| Stop | `docker compose down` |
| App logs | `docker compose logs -f fluffychat` |
| Bot logs | `docker compose logs -f circle-backend` |
| After changing the Auth0 values in `.env` | `./scripts/setup-synapse.sh && docker compose restart synapse` |
| After changing the Sarvam key in `.env` | `docker compose up -d circle-backend` |

Synapse runs at http://localhost:8008 (server name `circle.local`). Each developer has their own users and rooms.

## Differences from FluffyChat

Spaces are removed: everything is a group or a direct chat. Groups that were in a space still show in the chat list.

## Updating an older setup

After pulling these changes into a setup you already had, run this once. It applies the privacy settings for wishlists and a higher message limit, which the bot needs in group battles:

```bash
./scripts/setup-synapse.sh
docker compose restart synapse
docker compose up -d --build
```

**If challenges show a 403 error,** the web server can't read the files. Run `chmod -R a+rX challenges nginx`.

## License

`fluffychat/` is a modified copy of FluffyChat, licensed under AGPL-3.0. If others use our version, its source must be available to them.

## Create a test user without Auth0

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```
