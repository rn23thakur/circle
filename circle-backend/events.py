"""Events: birthdays, anniversaries, trips or anything else people want to be told about.

The app keeps every event as room state (`circle.event`, one state key per event):

- A person's own events are in their private chat with the bot, so nobody else can read
  them. The bot gives a copy to the people who were added. They have to accept, and until
  all of them did, only the owner hears about the event.
- A group's events are in the group itself. The server lets only admins change those.

On the day, the bot tells the chosen groups and people. An event looks like this, see
fluffychat/lib/circle/events/circle_event.dart:
{title, description, day, month, year, yearly, birthday,
 owner, with: [users], accepted: [users], declined: [users], groups: [rooms], people: [users]}
Those of groups have only the first line, and the bot adds their `group`.
"""

import calendar
import logging
import re
import time
import unicodedata
from datetime import date, datetime

import httpx

from scores import IST

log = logging.getLogger("events")

EVENT = "circle.event"
REMINDER_KEY = "circle.reminder"  # marks the bot's messages, so the app can add an icon
ROOM_TYPE = "circle.events"  # the type of the private chats

FIRST_HOUR = 9  # India time. Nobody wants a notification at midnight
CHECK_SECONDS = 5 * 60
MAX_TITLE = 100
MAX_DESCRIPTION = 500
MAX_LIST = 100
MAX_MESSAGE = 400
VALID_ID = re.compile(r"[A-Za-z0-9_-]{1,64}")

PROMPT = """Write one short message for a chat of family or friends, about something that is \
happening today.

Event: {title}
Description: {description}
Added by: {names}
{years}
First work out from the event and the description who or what it is about. That is often not \
the people who added it: it can be their child, a parent, a friend, a pet or a plan. "My" and \
"our" in the event or description mean the people who added it, so "my son" added by Meera is \
Meera's son.

- Tell everyone what is happening today and who it is about, using what the description says.
- If it is something to celebrate, send the wishes to the one it is about. Congratulate the \
people who added it only if it is about themselves, such as their own anniversary, wedding or \
new job. If it is a plan, such as a trip or a dinner, be friendly. If it is sad, such as a \
death anniversary, be gentle and don't congratulate.
- Say how the one it is about belongs to the people who added it, such as "Meera's son Kabir".
- Use only the facts above. Don't make up places, times or memories.
- Write the names of the people who added it exactly as above. Correct obvious typing mistakes \
in the rest.
- Sound like a warm friend, not like an announcement. Don't write about yourself ("I").
- At most 2 sentences, in the language of the event. No emojis, hashtags or signature.
- Reply with the message only.

Examples:
Event: kabirs birthday / Description: my son turns 5 / Added by: Meera
Today is Kabir's birthday, and Meera's little boy turns 5! Happy birthday, Kabir!

Event: Anniversary / Description: none / Added by: Asha and Vikram
Today is Asha and Vikram's anniversary. Congratulations to you both, and many more happy years!

Event: Goa trip / Description: train at 6, bring snacks / Added by: the whole group
The Goa trip starts today! The train is at 6, so don't forget the snacks."""


def clean_list(value, sigil: str, server: str = "") -> list[str]:
    """Anyone can write anything into the chat, so keep only what makes sense."""
    if not isinstance(value, list):
        return []
    ids = [v for v in value if isinstance(v, str) and v.startswith(sigil) and v.endswith(server)]
    return list(dict.fromkeys(ids))[:MAX_LIST]


def clean_details(content: dict) -> dict | None:
    """What every event has. Returns None when it isn't a valid one."""
    title = " ".join(str(content.get("title") or "").split())[:MAX_TITLE]
    day, month, year = (content.get(key) for key in ("day", "month", "year"))
    if not title or not all(type(n) is int for n in (day, month, year)):
        return None
    try:
        date(year, month, day)
    except (ValueError, OverflowError):
        return None
    return {
        "title": title,
        "description": str(content.get("description") or "").strip()[:MAX_DESCRIPTION],
        "day": day, "month": month, "year": year,
        "yearly": content.get("yearly") is True,
    }  # fmt: skip


def clean_event(content: dict, sender: str, saved: dict | None = None) -> dict | None:
    """A person's own event. People can accept only for themselves."""
    event = clean_details(content)
    if event is None:
        return None
    owner = saved["owner"] if saved else sender
    server = ":" + owner.split(":", 1)[-1]
    birthday = content.get("birthday") is True  # the owner's own
    added = [] if birthday else [
        user for user in clean_list(content.get("with"), "@", server) if user != owner
    ]  # fmt: skip
    accepted = set(saved["accepted"] if saved else [])
    if sender in clean_list(content.get("accepted"), "@"):
        accepted.add(sender)
    return {
        **event,
        "yearly": birthday or event["yearly"],
        "birthday": birthday,
        "owner": owner,
        "with": added,
        "accepted": [user for user in added if user in accepted],
        "declined": [user for user in (saved["declined"] if saved else []) if user in added],
        "groups": clean_list(content.get("groups"), "!"),
        "people": clean_list(content.get("people"), "@", server),
    }


def is_on(event: dict, today: date) -> bool:
    """29 February counts as the 28th in other years."""
    if not event["yearly"]:
        return date(event["year"], event["month"], event["day"]) == today
    day = event["day"]
    if (event["month"], day) == (2, 29) and not calendar.isleap(today.year):
        day = 28
    return (event["month"], day) == (today.month, today.day) and today.year >= event["year"]


def join_names(names: list[str]) -> str:
    return names[0] if len(names) == 1 else f"{', '.join(names[:-1])} and {names[-1]}"


def holders(event: dict) -> list[str]:
    """Everyone who has the event on their list: the owner and those who didn't decline."""
    return [event["owner"], *(user for user in event["with"] if user not in event["declined"])]


def hosts(event: dict) -> list[str]:
    """Whose event it is by now."""
    return [event["owner"], *event["accepted"]]


def all_accepted(event: dict) -> bool:
    return set(event["with"]) == set(event["accepted"])


def plain_text(event: dict, names: list[str]) -> str:
    """The message when the language model has none."""
    if event.get("birthday"):
        text = f"Today is {names[0]}'s birthday. Send your wishes!"
    elif len(names) == 1:
        # It may be about someone else, such as their child or pet
        text = f"{names[0]} added an event for today: {event['title']}."
    elif names:
        text = f"Today is a special day for {join_names(names)}: {event['title']}."
    else:
        text = f"Today: {event['title']}."
    return f"{text} {event['description']}".strip()


def tidy(text: str) -> str:
    """The app has no emojis, but models love them."""
    text = "".join(c for c in text if unicodedata.category(c) not in ("So", "Sk", "Cs"))
    return " ".join(text.replace("\ufe0f", "").split()).strip("\"“” ")


class Events:
    def __init__(self, store, write=None, now=lambda: datetime.now(IST)):
        """`write` turns a prompt into text, see sarvam.py."""
        self.store = store
        self.write = write
        self.now = now
        self.next_check = 0.0

    def find(self, event_id: str) -> dict | None:
        event = self.store.find_event(event_id)
        # Events from before these existed
        return event and {"description": "", "accepted": [], "declined": [], **event}

    # What people change in the app

    def on_event(self, bot, room_id: str, event: dict) -> None:
        sender, event_id, content = event["sender"], event.get("state_key", ""), event["content"]
        # Synapse can send an old state again, which must not undo a newer change
        if not VALID_ID.fullmatch(event_id) or self.store.is_handled(event["event_id"]):
            return
        self.store.set_handled(event["event_id"])
        if bot.room_type(room_id) != ROOM_TYPE:
            self.on_group_event(room_id, sender, event_id, content)
        elif set(bot.members(room_id)) == {sender}:
            self.store.set_chat(sender, room_id)
            self.on_own_event(bot, sender, event_id, content)

    def on_group_event(self, room_id: str, sender: str, event_id: str, content: dict) -> None:
        # Two groups may use the same id
        event_id = f"{room_id}|{event_id}"
        event = clean_details(content)
        if event:
            self.store.save_event(event_id, {**event, "owner": sender, "group": room_id})
            self.next_check = 0.0  # it may be today
        elif not content:
            self.store.delete_event(event_id)

    def on_own_event(self, bot, sender: str, event_id: str, content: dict) -> None:
        saved = self.find(event_id)
        if saved and sender not in holders(saved):
            return
        if not content:
            if saved and sender in hosts(saved):
                self.store.delete_event(event_id)
                self.share(bot, event_id, {}, [u for u in holders(saved) if u != sender])
            elif saved:
                self.answer(bot, event_id, saved, sender, "declined")
            return
        new = clean_event(content, sender, saved)
        if new is None or new == saved:
            return
        if saved and sender not in hosts(saved):
            # The invited can only answer
            if sender in new["accepted"]:
                self.answer(bot, event_id, saved, sender, "accepted")
            return
        self.save(bot, event_id, new)

        before = holders(saved) if saved else [sender]
        self.share(bot, event_id, {}, [u for u in before if u not in holders(new)])
        name = bot.display_name(sender)
        for user in holders(new):
            if user not in before:
                text = (
                    f"{name} invited you to an event: {new['title']}, on {new['day']} "
                    f"{calendar.month_name[new['month']]}. The others are told on the day if "
                    "you accept."
                )
                self.try_for(user, self.tell, bot, user, text, event_id)

    def answer(self, bot, event_id: str, event: dict, user: str, answer: str) -> None:
        self.save(bot, event_id, {**event, answer: [*event[answer], user]})
        text = f"{bot.display_name(user)} {answer} your event: {event['title']}"
        self.try_for(event["owner"], self.tell, bot, event["owner"], text)

    def save(self, bot, event_id: str, event: dict) -> None:
        self.store.save_event(event_id, event)
        self.share(bot, event_id, event, holders(event))
        self.next_check = 0.0  # it may be today

    def share(self, bot, event_id: str, content: dict, users: list[str]) -> None:
        for user in users:
            self.try_for(user, self.copy_to, bot, user, event_id, content)

    def copy_to(self, bot, user: str, event_id: str, content: dict) -> None:
        bot.set_state(self.chat_with(bot, user), EVENT, event_id, content)

    def tell(self, bot, user: str, text: str, invitation: str | None = None) -> None:
        bot.send(self.chat_with(bot, user), self.message(text, invitation))

    def chat_with(self, bot, user: str) -> str:
        """The person's private chat with the bot, which is made when there is none."""
        room_id = self.store.find_chat(user)
        if not room_id or not bot.is_in_room(room_id, user):
            room_id = bot.create_chat(user, ROOM_TYPE)
            self.store.set_chat(user, room_id)
        return room_id

    def try_for(self, who: str, action, *args) -> None:
        """One person or group must not affect the others."""
        try:
            action(*args)
        except httpx.HTTPStatusError as error:
            log.warning("Could not reach %s: %s", who, error)

    def message(self, text: str, invitation: str | None = None) -> dict:
        details = {"invitation": invitation} if invitation else {}
        return {"msgtype": "m.text", "body": text, REMINDER_KEY: details}

    # On the day

    def on_tick(self, bot) -> None:
        now = self.now()
        if now.hour < FIRST_HOUR or time.monotonic() < self.next_check:
            return
        self.next_check = time.monotonic() + CHECK_SECONDS
        for event_id, _ in self.store.all_events():
            event = self.find(event_id)
            if event and is_on(event, now.date()):
                self.announce(bot, event_id, event, now.date())

    def announce(self, bot, event_id: str, event: dict, today: date) -> None:
        """Tells everyone once: in a chosen group, or else in their chat with the bot."""
        day = today.isoformat()
        if "group" in event:
            names, groups, people = [], [event["group"]], []
        else:
            names = [bot.display_name(user) for user in hosts(event)]
            # Nobody else hears about it before everyone who was added agreed
            ready = all_accepted(event)
            groups, people = (event["groups"], event["people"]) if ready else ([], [])

        texts: list[str] = []  # written once, and only if someone wasn't told yet

        def text() -> str:
            if not texts:
                texts.append(self.compose(event, names, today))
            return texts[0]

        told: set[str] = set()
        for room_id in groups:
            def tell_group(room_id=room_id) -> None:
                members = set(bot.members(room_id))
                # People can only notify groups they are in
                if "group" in event or members & set(hosts(event)):
                    self.send_once(bot, room_id, event_id, day, room_id, text)
                    told.update(members)

            self.try_for(room_id, tell_group)
        if "group" in event:
            return

        def own_text() -> str:
            if event.get("birthday"):
                return f"Happy birthday, {names[0]}!"
            return f"Reminder: {event['title']} is today. {event['description']}".strip()

        for user in hosts(event):
            if user not in told or event.get("birthday"):
                self.try_for(user, self.send_once, bot, user, event_id, day, None, own_text)
        for user in people:
            if user not in told and user not in hosts(event):
                self.try_for(user, self.send_once, bot, user, event_id, day, None, text)

    def send_once(self, bot, target: str, event_id: str, day: str, room_id, text) -> None:
        if self.store.is_announced(event_id, target, day):
            return
        bot.send(room_id or self.chat_with(bot, target), self.message(text()))
        self.store.set_announced(event_id, target, day)

    def compose(self, event: dict, names: list[str], today: date) -> str:
        """Lets the language model write the message, or uses a plain one."""
        if self.write is None:
            return plain_text(event, names)
        # Not for birthdays: nobody asked how old someone gets
        years = 0 if event.get("birthday") else today.year - event["year"]
        prompt = PROMPT.format(
            title=f"{names[0]}'s birthday" if event.get("birthday") else event["title"],
            description=event["description"] or "none",
            names=join_names(names) if names else "the whole group",
            years=f"It first happened {years} year(s) ago.\n" if years > 0 else "",
        )
        try:
            text = tidy(self.write(prompt))
        except Exception:
            log.exception("Could not write a message for an event")
            return plain_text(event, names)
        # A couple's names belong in it, but one person's event can be about someone else
        needed = names if event.get("birthday") or len(names) > 1 else []
        if 0 < len(text) <= MAX_MESSAGE and all(n.casefold() in text.casefold() for n in needed):
            return text
        log.warning("Unusable message for an event: %r", text[:200])
        return plain_text(event, names)
