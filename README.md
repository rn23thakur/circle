# Circle

Family group chat on [Matrix](https://matrix.org): a branded [FluffyChat](https://github.com/krille-chan/fluffychat) web app (in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server, run with Docker.

## What works

- Direct and group chats, with voice notes
- Voice and video calls ([LiveKit](https://livekit.io)), with live captions translated into 11 languages
- Group and personal wishlists
- A vault for documents, your own and one for each group, with a scanner and folders that fill themselves
- Events such as birthdays and anniversaries, with reminders for the groups and people you choose
- Nudges to keep in touch: private, opt-in reminders when someone drifts away, see [docs/nudges.md](docs/nudges.md)
- Notifications with the tab closed (Web Push)
- Challenges: Tongue Twister, Name It and Quick Quiz, with leaderboards and battles between groups
- The app and the challenges in ten languages, and incoming messages translated into yours

**Limits:** web only. Other devices need HTTPS (see [Other devices](#other-devices)). New chats are not end-to-end encrypted, and there are no Spaces.

## Run it

You need Docker Desktop and Git (on Windows, use WSL).

```bash
cp .env.example .env          # fill in the Auth0 values, or leave them empty
./scripts/setup-synapse.sh
docker compose up -d --build  # the first build takes a while
```

Open http://localhost:5181.

## Nudges and notifications

Both are off until turned on under Settings > Notifications. Run `./scripts/setup-synapse.sh`
again once to make the Web Push key, then `docker compose up -d --build`.

- Demo with a made-up family: `./scripts/demo.sh` makes four accounts and five weeks of
  chat. Sign in as one, then `./scripts/demo.sh nudge`
- Send what is due now: `docker compose exec circle-backend python nudge_now.py`
- Check that notifications arrive: add `--test @you:circle.local`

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

## Test it

**Two users:** with Auth0, sign in as two different accounts, one in a normal window and one in a private window. Without Auth0, create each user with this command and sign in with the username only:

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```

**Calls:** open a chat between the two users and press the phone button.

**Captions:** with `SARVAM_API_KEY` in `.env`, press the CC button in a call. You read what others say; they don't need to do anything. While someone reads captions, the speakers' microphones are sent to Sarvam AI, and a note in the call says so.

**Languages:** English, Hindi, Marathi, Bengali, Punjabi, Gujarati, Tamil, Telugu, Kannada and Malayalam. Prepare them once with `SARVAM_API_KEY` in `.env`, before building the app:

```bash
./scripts/make-languages.sh
docker compose up -d --build
```

It translates the texts of the app and the challenges, and writes the questions of Quick Quiz. The results are ordinary files in the repo, so commit them. Run it again after adding texts: it only fills in what is missing, and keeps what you corrected by hand. A text without a translation shows in English.

People choose their language on the sign-in page, or later under **Language** in the profile menu. After that, messages from others show in that language, with a **View original** button. For this they are sent to Sarvam, except in encrypted chats, and are only kept in memory. The switch is in the same place.

**Phone numbers:** the app asks everyone for theirs after signing in. Others can then find them with the complete number, and see their name and picture, never the number. Numbers are **not verified**, so anyone can enter a number that nobody else has added yet. To free a number for its owner:

```bash
docker compose exec phones python phones.py remove "98765 43210"
```

**Challenges:** add `SARVAM_API_KEY` to `.env`, then:

```bash
./scripts/setup-bot.sh
docker compose up -d --build circle-backend
```

Invite `@circle-bot:circle.local` to a group and open **Challenges** (trophy icon). Recordings made there are sent to Sarvam AI.

**Vault:** add `SARVAM_API_KEY` to `.env` and open **Vault** (lock icon), or a group's details. **Add a document** scans with the camera, or takes a photo or PDF. With "Choose for me", the first pages are sent to Sarvam's Document API, which recognises the kind of document. That decides its folder and name. Your own vault also shows the documents of your groups.

- Only you get to see the list of your own documents. A group's documents are for all its members.
- Files are not end-to-end encrypted: whoever runs the server can read them. Removing a document takes it off the list, but the file stays on the server.
- The folders and the kinds of documents are in `circle-backend/vault.py`.

**Events:** the same bot sends the reminders, so it must be running. Open **Events** (calendar icon) and add one with today's date. The message goes out once, from 9 AM India time, and is written by Sarvam AI from the event's name, description and people. People who are added to an event have to accept before anyone else is told. Group events can only be set by group admins.

## Let others try it

```bash
./scripts/share.sh        # prints a temporary public link
./scripts/share.sh stop   # closes it
```

The link comes from a free [Cloudflare quick tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/) and works while this computer is on. A new start gives a new link, but rebuilding the app doesn't.

- **Sign-in:** with Auth0, add the callback URL that the script prints. New people join the group "Circle testers" by themselves. To join it yourself, search for `#circle-testers:circle.local`.
- **Calls** need LiveKit Cloud, because the tunnel can't carry them. Create a free project, add its URL, key and secret to `.env` (see `.env.example`), and start sharing again. Without that there is no call button while you share.
- Anyone with the link can sign up, and uses your Sarvam credits. Synapse's admin API isn't reachable through the link.

## While developing

| Task | Command |
|---|---|
| Apply app changes, then refresh the browser | `docker compose up -d --build fluffychat` |
| Apply `.env` or setup changes, or update an older setup | `./scripts/setup-synapse.sh && docker compose up -d --build && docker compose restart synapse` |
| Logs | `docker compose logs -f <service>` |
| Stop | `docker compose down` |

Services: `fluffychat`, `synapse`, `circle-backend`, `captions`, `vault`, `translate`, `phones`, `livekit`, `lk-jwt-service`.

Challenge screens can be edited without a rebuild: see [challenges/README.md](challenges/README.md). If they show a 403 error, run `chmod -R a+rX challenges nginx`.

## License

`fluffychat/` is a modified copy of FluffyChat, licensed under AGPL-3.0. If others use our version, its source must be available to them.
