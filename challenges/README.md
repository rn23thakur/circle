# Challenge screens

Each folder here is one challenge, shown in the app under **Challenges**. A screen is an ordinary web page, so you can use plain HTML and JavaScript or any framework that builds to static files.

## Add a challenge

1. Copy the template. Folder names use lowercase letters, numbers and dashes:
   ```bash
   cp -r challenges/_template challenges/photo-hunt
   ```
2. Build your screen in `challenges/photo-hunt/index.html`.
3. Add it to `challenges/index.json`:
   ```json
   {
     "id": "photo-hunt",
     "title": "Photo Hunt",
     "description": "Find five things before Sunday.",
     "version": "1",
     "starts": "2027-01-04T00:00:00+05:30",
     "ends": "2027-01-11T00:00:00+05:30"
   }
   ```
   `id` must match the folder. `starts` and `ends` are optional; outside those times the challenge is hidden.
4. Add `icon.png` to your folder: one colour on a transparent background, at least 96 x 96. The app tints it to match light or dark mode.
5. Refresh the app. No rebuild or restart is needed.

**While developing,** open http://localhost:5181/challenges/photo-hunt/ directly. This is preview mode: messages you send come straight back, and `Circle.simulateBot()` pretends to be the bot.

**To remove a challenge,** delete its entry from `index.json`.

With React, Vite or similar, set the base path to `./` and copy the build output into the folder.

## Talking to the app

Load `../sdk/circle.js`, and `../sdk/circle.css` for the Circle look. All of these return promises except `onMessage` and `simulateBot`.

| Call | What it does |
|---|---|
| `Circle.ready()` | Returns `{ me, group, bot, challenge, darkMode, language, code }`. Call this first |
| `Circle.t(key, values)` | A text from `sdk/strings/` in the player's language, after `ready()`. In HTML, use `data-t="key"` |
| `Circle.send(data)` | Sends `data` to this challenge's screens in the group, and to the bot. It doesn't show in the chat |
| `Circle.share(text, data)` | Lets the user pick a group and posts `text` there, with a button that opens this challenge |
| `Circle.onMessage(fn)` | Runs `fn` for each new message of this challenge |
| `Circle.getHistory()` | This challenge's last 250 messages in the group, oldest first |
| `Circle.record()` | Starts the microphone. Then `stop()` gives a recording (empty in preview mode) |
| `Circle.sendVoice(recording, data)` | Sends a recording to the screens and the bot |
| `Circle.getAudio(messageId)` | Returns a playable URL for a message's audio |
| `Circle.inviteBot()` | Invites the Circle bot to the group |

A message looks like `{ id, sender, fromBot, time, data }`.

## Languages

Challenges ship in all ten languages of the app: English, Hindi, Marathi, Bengali, Punjabi, Gujarati, Tamil, Telugu, Kannada and Malayalam.

1. Put your texts in `sdk/strings/en.json`, also `photo-hunt.title` and `photo-hunt.description` for the list in the app. Texts of the bot start with `bot.` and come from `TEXTS` in `circle-backend/challenges/game.py`.
2. Run `./scripts/make-languages.sh games` before deploying. It writes the other files with Sarvam and keeps what you corrected by hand.

To see a language in preview mode, add `?language=hi` to the address.

## Games with scores

`sdk/game.js` has what Circle's own games share: rounds, recording, results, leaderboards, sharing and group battles. A game adds its `#play` card and calls `startGame`. `name-it` is the shortest example. The bot's half is `circle-backend/challenges/game.py`: make a subclass of `Game` with `create` and `judge`, and add it to `main.py`, `TITLES` and `index.json`.

"This week" adds up each player's best score of the week in every game, so all games score from 0 to 100.

## Sharing

Every challenge needs a Share button, shown once the player has finished. `Circle.share` does the rest:

```js
await Circle.share('I found all five things. Can you?', { code: 'K7M2QX' })
```

`code` is optional. Use it when a group can have several rounds: whoever opens the shared message gets the same `code` from `Circle.ready()`.

## Layout

Circle is a desktop web app first, so fill the window. Put the main content and the extras in two `<div class="column">` elements inside `<main>`: they sit side by side on wide windows and stack on phones.

## Icons

Use icons, not emojis. `circle.css` includes `challenge`, `record`, `stop`, `listen`, `bot`, `add`, `battle`, `share`, `rank-1`, `rank-2`, `rank-3`:

```html
<i class="icon icon-record" aria-hidden="true"></i>
```

The originals and the drawing rules are in `design/icons/ui/`.

## Rules

- **Scores must come from the bot.** Anyone can send a message with any `data`, so check `message.fromBot` before trusting a result.
- **Don't put secrets here.** Everyone can read these files. API keys belong in `circle-backend/`.
- **Only add screens you trust.** A screen acts as the current user in the group.
- **Use `Circle.record()` for audio.** The browser blocks the microphone and camera inside a screen, so the app records for you.
- `localStorage` and cookies are not available, because screens run isolated from the app. Keep state in messages.
- `Circle.send` data is visible to everyone in the group and cannot use decimal numbers (a Matrix rule).

## Connecting the bot

Everything on a screen is a `circle.challenge` event, which the chat hides. The bot answers with `bot.send_activity(room_id, {"challenge": "photo-hunt", "type": "score", "points": 90})`, using your challenge's ID.

Use `bot.send_text` only to announce a new challenge, because it notifies the whole group. With `data={"challenge": "photo-hunt", "type": "release"}` the message gets a button that opens your screen. See `circle-backend/challenges/tongue_twister.py`.
