# Features

[← Back to the README](../README.md)

## Where to find things

The bar on the left has, from top to bottom: **Chats**, **Wishlists**, **Events**, **Vault** and **Challenges**. A group's own tools are under **⋯ > Chat details > Together**. Your settings are behind your picture, next to the search field.

![Chat details of a group, with expenses, vault, wishlist and relationship tree](screenshots/group-details.png)

## Sign in

The first screen. Choose the language at the top right. The **⋯** menu next to it has password sign-in.

![The Circle sign-in screen](screenshots/sign-in.png)

## Chats

**Where:** the Chats tab. Direct and group chats, photos, files, reactions, replies and voice notes (the microphone next to the message field). 

![A group chat](screenshots/chat.png)

## Phone numbers

**Where:** the app asks everyone for theirs after signing in. Others can then find them with the complete number, and see their name and picture, never the number.

Numbers are **not verified**, so anyone can enter a number that nobody else has added yet. To free a number for its owner:

```bash
docker compose exec phones python phones.py remove "98765 43210"
```

## Calls and live captions

**Where:** the phone button at the top of a chat. Voice and video calls through [LiveKit](https://livekit.io), with screen sharing and raising a hand.

Press **CC** to read what others say, translated into the language you pick from 11. The others don't need to do anything. While someone reads captions, the speakers' microphones are sent to Sarvam, and a note in the call says so.

![A call with live captions](screenshots/call-captions.png)

## Ten languages and message translation

**Where:** your picture > **Language**. English, Hindi, Marathi, Bengali, Punjabi, Gujarati, Tamil, Telugu, Kannada and Malayalam.

![The language picker](screenshots/languages.png)

The app changes language, and messages from others show in yours, with a **View original** button. For this they are sent to Sarvam, except in encrypted chats, and are only kept in memory. The switch is in the same dialog.

![The same group chat in Hindi](screenshots/translation.png)

## Split expenses

**Where:** a group's **Chat details > Split expenses**. The card also shows in the chat, and a bar at the top of the group says where you stand. **Balances** lists the fewest payments that settle everyone, with **Mark paid**.

![Balances of a shared trip](screenshots/expenses.png)

## Relationship tree

**Where:** a group's **Chat details > Relationship tree**. Shows how the members are related.

![A family's relationship tree](screenshots/relationship-tree.png)

## Wishlists

**Where:** the Wishlists tab, or a group's **⋯ > Wishlist**. Each group has a shared list, and each person has their own, which people in their groups can see.

![A group wishlist](screenshots/wishlist.png)

## Events and reminders

**Where:** the Events tab. Birthdays, anniversaries and trips, with reminders for the groups and people you choose.

![Upcoming events](screenshots/events.png)

The bot sends the reminders, so `circle-backend` must be running. A reminder goes out once, from 9 AM India time, written by Sarvam from the event's name, description and people. People added to an event have to accept before anyone else is told. Group events can only be set by group admins.

## Vault

**Where:** the Vault tab, or a group's **Chat details > Vault**. Documents of your own and of each group, sorted into folders.

![The vault with a sorted bill](screenshots/vault.png)

**Add a document** scans with the camera, or takes a photo or PDF, then crops and cleans it up.

![The document scanner](screenshots/scanner.png)

With **Choose for me**, the first pages are sent to Sarvam's Document API, which recognises the kind of document. That decides its folder and name.

- Only you see the list of your own documents. A group's documents are for all its members.
- Files are not end-to-end encrypted: whoever runs the server can read them. Removing a document takes it off the list, but the file stays on the server.
- The folders and kinds of documents are in `circle-backend/vault.py`.

## Challenges

**Where:** the Challenges tab (trophy). Tongue Twister, Name It and Quick Quiz, with leaderboards and battles between groups. The bot must be in the group.

![The list of challenges](screenshots/challenges.png)

![Recording a tongue twister](screenshots/tongue-twister.png)

Recordings are sent to Sarvam. To add a challenge of your own, see [challenges/README.md](../challenges/README.md).

## Nudges to keep in touch

**Where:** turn on under **Settings > Notifications**. They arrive in your own chat with `circle-bot`. When someone drifts away, Circle privately suggests getting in touch. See [nudges.md](nudges.md).

![A nudge from the Circle bot](screenshots/nudge.png)

To send what is due now: `docker compose exec circle-backend python nudge_now.py`

## Notifications

**Where:** **Settings > Notifications**. Both nudges and Web Push are off until you turn them on. To check that notifications arrive, add `--test @you:circle.local` to the command above.

![Notification settings](screenshots/notifications.png)
