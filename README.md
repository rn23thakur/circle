# Circle

Family group chat on [Matrix](https://matrix.org): a branded [FluffyChat](https://github.com/krille-chan/fluffychat) web app (in `fluffychat/`) and a local [Synapse](https://github.com/element-hq/synapse) server, run with Docker.

## What works

- Direct and group chats, with voice notes
- Voice and video calls ([LiveKit](https://livekit.io)), with live captions translated into 11 languages
- Group and personal wishlists
- Events such as birthdays and anniversaries, with reminders for the groups and people you choose
- Challenges, such as the Sarvam AI tongue twister, including battles between groups

**Limits:** web only, and only on the computer running Docker (other devices would need HTTPS). New chats are not end-to-end encrypted, and there are no Spaces.

## Run it

You need Docker Desktop and Git (on Windows, use WSL).

```bash
cp .env.example .env          # fill in the Auth0 values, or leave them empty
./scripts/setup-synapse.sh
docker compose up -d --build  # the first build takes a while
```

Open http://localhost:5181.

## Test it

**Two users:** with Auth0, sign in as two different accounts, one in a normal window and one in a private window. Without Auth0, create each user with this command and sign in with the username only:

```bash
docker compose exec synapse register_new_matrix_user -c /data/homeserver.yaml http://localhost:8008
```

**Calls:** open a chat between the two users and press the phone button.

**Captions:** with `SARVAM_API_KEY` in `.env`, press the CC button in a call. You read what others say; they don't need to do anything. While someone reads captions, the speakers' microphones are sent to Sarvam AI, and a note in the call says so.

**Challenges:** add `SARVAM_API_KEY` to `.env`, then:

```bash
./scripts/setup-bot.sh
docker compose up -d --build circle-backend
```

Invite `@circle-bot:circle.local` to a group and open **Challenges** (trophy icon). Recordings made there are sent to Sarvam AI.

**Events:** the same bot sends the reminders, so it must be running. Open **Events** (calendar icon) and add one with today's date. The message goes out once, from 9 AM India time, and is written by Sarvam AI from the event's name, description and people. People who are added to an event have to accept before anyone else is told. Group events can only be set by group admins.

## While developing

| Task | Command |
|---|---|
| Apply app changes, then refresh the browser | `docker compose up -d --build fluffychat` |
| Apply `.env` or setup changes, or update an older setup | `./scripts/setup-synapse.sh && docker compose up -d --build && docker compose restart synapse` |
| Logs | `docker compose logs -f <service>` |
| Stop | `docker compose down` |

Services: `fluffychat`, `synapse`, `circle-backend`, `captions`, `livekit`, `lk-jwt-service`.

Challenge screens can be edited without a rebuild: see [challenges/README.md](challenges/README.md). If they show a 403 error, run `chmod -R a+rX challenges nginx`.

## License

`fluffychat/` is a modified copy of FluffyChat, licensed under AGPL-3.0. If others use our version, its source must be available to them.
