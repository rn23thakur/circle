# Circle

Family group chat on [Matrix](https://matrix.org): a branded [FluffyChat](https://github.com/krille-chan/fluffychat) web app (in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server, run with Docker. [Sarvam AI](https://www.sarvam.ai) does the translation, captions, document sorting and challenges.

**Live app:** https://circle.aryanthakur.tech/#/home

**Landing page:** https://circle.aryanthakur.tech/landing/

[![The Circle landing page: family and friends start far apart, then Circle brings them together](docs/landing.gif)](https://circle.aryanthakur.tech/landing/)

![The Sharma Parivaar group chat in Circle](docs/screenshots/chat.png)

- [Set up](#set-up)
- [Features](docs/features.md), with screenshots
- [Other devices](#other-devices), [Deploy](#deploy), [Let others try it](#let-others-try-it), [While developing](#while-developing)

## Set up

### 1. What you need

- Docker Desktop and Git (on Windows, use WSL)
- A [Sarvam AI](https://www.sarvam.ai) API key, for translation, captions, vault sorting, challenges, event reminders and nudges. Chat and calls work without it
- Optional: an [Auth0](https://auth0.com) application (Regular Web Application), for sign-in with email or Google

### 2. Configure

```bash
cp .env.example .env
```

In `.env`:

| Setting | Value |
|---|---|
| `SARVAM_API_KEY` | Your Sarvam key |
| `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` | From Auth0, or leave all three empty. The issuer is `https://<your Auth0 domain>/` |

With Auth0, add `http://localhost:8008/_synapse/client/oidc/callback` to the application's **Allowed Callback URLs**.

Leave the other settings as they are. The scripts fill in the passwords, secrets and keys.

### 3. Start

```bash
./scripts/setup-synapse.sh       # Synapse config, call secret, Web Push key
docker compose up -d --build     # the first build takes a while
./scripts/setup-bot.sh           # the Circle bot: challenges, reminders, nudges
docker compose up -d             # gives the bot its new password
```

Open http://localhost:5181.

### 4. Check that everything runs

```bash
docker compose ps
```

These eleven services should be up. If one is missing, the features next to it don't work; `docker compose up -d` starts it.

| Service | What needs it |
|---|---|
| `fluffychat`, `synapse` | Everything |
| `livekit`, `lk-jwt-service`, `circle-local` | Voice and video calls |
| `sygnal` | Notifications while Circle is closed |
| `circle-backend` | Challenges, event reminders, nudges |
| `captions` | Live captions in calls |
| `vault` | Automatic folders in the vault |
| `translate` | Message translation |
| `phones` | Finding people by phone number |

`captions`, `vault`, `translate` and the bot in `circle-backend` need `SARVAM_API_KEY` and stop by themselves without it.

### 5. Create users

With Auth0, sign in with two different accounts, one in a normal window and one in a private window.

Without Auth0, create each user:

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```

Then choose **⋯ > Login with Matrix-ID** on the first screen and enter the **username only**, not the full `@name:circle.local`.

### 6. Turn features on in the app

| Feature | How |
|---|---|
| Challenges, nudges, event reminders | Invite `@circle-bot:circle.local` to your group |
| Nudges | **Settings > Notifications > Nudges to keep in touch** |
| Notifications with the tab closed | **Settings > Notifications > Notifications when Circle is closed** |
| Language and message translation | On the sign-in page, or **Language** in the profile menu |

### Optional: a demo family

```bash
./scripts/demo.sh          # four accounts, one group, five weeks of chat
./scripts/demo.sh nudge    # sends the family's nudges now
```

The script prints the password. Sign in as `demo-meera`, `demo-dadi`, `demo-kabir` or `demo-ravi` through **⋯ > Login with Matrix-ID**. Running it again starts the family afresh. The screenshots in [Features](docs/features.md) use this family, with some extra sample data.

The demo group has no call button. To try calls, open a direct chat between two of the family, or create a new group in the app.

## Add or change texts

The translations are files in the repo, so you don't need this to run Circle. After adding texts:

```bash
./scripts/make-languages.sh
docker compose up -d --build
```

It translates the new texts of the app and the challenges, and writes the questions of Quick Quiz. It keeps what you corrected by hand. A text without a translation shows in English. Commit the results. The script needs Linux or WSL.

## Other devices

With [Tailscale](https://tailscale.com) on every device, and MagicDNS and HTTPS Certificates enabled in its admin console:

1. In `.env`, set `PUBLIC_HOST` to this computer's Tailscale name (`<machine>.<tailnet>.ts.net`) and `LIVEKIT_NODE_IP` to the output of `tailscale ip -4`.
2. With Auth0, also allow the callback URL `https://<PUBLIC_HOST>:8008/_synapse/client/oidc/callback`.
3. Run:

```bash
for port in 5181 8008 8090 7880; do tailscale serve --bg --https=$port http://127.0.0.1:$port; done
./scripts/setup-synapse.sh && docker compose up -d && docker compose restart synapse
```

Open `https://<PUBLIC_HOST>:5181`.

## Deploy

Pushes to `main` build the images and update the server: see [deploy/README.md](deploy/README.md).

## Let others try it

```bash
./scripts/share.sh        # prints a temporary public link
./scripts/share.sh stop   # closes it
```

The link comes from a free [Cloudflare quick tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/) and works while this computer is on. A new start gives a new link, but rebuilding the app doesn't.

- **Sign-in:** with Auth0, add the callback URL that the script prints. New people join the group "Circle testers" by themselves. To join it yourself, search for `#circle-testers:circle.local`.
- **Calls** need LiveKit Cloud, because the tunnel can't carry them. Create a free project, add its URL, key and secret to `.env` (see `.env.example`), and start sharing again. Without that there is no call button while you share. `./scripts/check-calls.sh` finds out why calls fail.
- Anyone with the link can sign up, and uses your Sarvam credits. Synapse's admin API isn't reachable through the link.

## While developing

| Task | Command |
|---|---|
| Apply app changes, then refresh the browser | `docker compose up -d --build fluffychat` |
| Apply `.env` or setup changes, or update an older setup | `./scripts/setup-synapse.sh && docker compose up -d --build && docker compose restart synapse` |
| Logs | `docker compose logs -f <service>` |
| Stop | `docker compose down` |

Challenge screens can be edited without a rebuild: see [challenges/README.md](challenges/README.md). If they show a 403 error, run `chmod -R a+rX challenges nginx`.

## License

`fluffychat/` is a modified copy of FluffyChat, licensed under AGPL-3.0. If others use our version, its source must be available to them.
