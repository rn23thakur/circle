# Nudges

Circle notices when someone has drifted away from a group and gently asks the people
close to them, and them, to talk again. Sarvam writes the message.

## Rules

- **Opt in.** Only people who turned nudges on get one, and only they are ever the
  subject of one. Others' messages only count towards who talks with whom.
- **Private.** A nudge goes to the person's own chat with the Circle bot, never to
  the group, and never says that anyone was counted or has been quiet.
- **Nothing is copied.** The bot reads a group's history from Synapse when it scores
  it, and stores only who opted in and when it last nudged them.
- **Code decides, the model writes.**

## Scoring (inspired by the [Orbit Model](https://github.com/orbit-love/orbit-model))

| Orbit idea | Here |
|---|---|
| Activity weights | text 2, reply 3, voice note 4, photo or file 3, game 3, reaction 1, capped per day |
| Presence | this week ÷ the person's own average week over the 4 before. Below 0.4 is quiet |
| Reach | strength between two people: replies, mentions and reactions 10, talking in the same conversation 1, fading 10% a month. Measured before the current week |
| Gravity | the same ratio for the whole group |

People with under two weeks of history, or who barely wrote before, are left alone.

Who is nudged, at most one a week each:

1. A quiet person who opted in.
2. The two opted-in people who talk with them most.
3. If the whole group cooled, its most regular member, with a game or event to suggest.

All numbers are in `circle-backend/nudges.json`.

## Delivery

The bot's message raises the usual notification while Circle is open. With the tab
closed, Synapse passes it to [Sygnal](https://github.com/element-hq/sygnal), which
sends a Web Push that `web/push_sw.js` shows.

## Demo

`./scripts/demo.sh` puts a made-up family on the server: four accounts, one group with
five weeks of chat in which Dadi goes quiet six days ago, a trip coming up, and everyone
opted in. Sign in as `demo-meera` (from the ⋯ menu of the first screen,
where password sign-in is), turn on notifications, and `./scripts/demo.sh nudge`
sends the nudges through the real bot. Running `demo.sh` again starts afresh.

The past dates come from a Synapse application service that only exists once the script
has made a `DEMO_TOKEN`, and can only act for `demo-*` accounts.
