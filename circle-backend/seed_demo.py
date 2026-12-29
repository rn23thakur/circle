"""Sets up the made-up family on this server, to show the nudges with (docs/nudges.md).

Run through ./scripts/demo.sh, which makes the accounts first:

    python seed_demo.py seed    # the group, its five weeks of chat and everyone's opt-in
    python seed_demo.py nudge   # sends their nudges now

The history gets its dates through an application service that Synapse only has when
DEMO_TOKEN is set, and that can act for the demo-* accounts only.
"""

import logging
import os
import sys
import time
import uuid
from datetime import datetime, timedelta
from functools import partial
from urllib.parse import quote

import httpx

from events import EVENT, ROOM_TYPE, Events
from matrix_bot import MatrixBot
from nudges import SETTING, Nudges
from sample_family import GROUP, NAMES, TRIP, timeline
from sarvam import Sarvam
from scores import IST, Scores

SERVER = "circle.local"
BOT = f"@circle-bot:{SERVER}"
JOIN_SECONDS = 60


def user_id(name: str) -> str:
    return f"@demo-{name}:{SERVER}"


class Family:
    """Acts for the demo accounts."""

    def __init__(self, homeserver: str, token: str):
        self.http = httpx.Client(
            base_url=homeserver, timeout=60, headers={"Authorization": f"Bearer {token}"}
        )

    def request(self, method: str, path: str, user: str, ts: datetime | None = None, **kwargs):
        params = {"user_id": user_id(user)}
        if ts:
            params["ts"] = int(ts.timestamp() * 1000)
        response = self.http.request(method, f"/_matrix/client/v3{path}", params=params, **kwargs)
        response.raise_for_status()
        return response.json()

    def leave_all(self, user: str) -> list[str]:
        """Removes what an earlier run made."""
        rooms = self.request("GET", "/joined_rooms", user)["joined_rooms"]
        for room_id in rooms:
            self.request("POST", f"/rooms/{quote(room_id)}/leave", user, json={})
            self.request("POST", f"/rooms/{quote(room_id)}/forget", user, json={})
        return rooms

    def send(self, user: str, room_id: str, kind: str, content: dict, at: datetime) -> str:
        path = f"/rooms/{quote(room_id)}/send/{kind}/{uuid.uuid4().hex}"
        return self.request("PUT", path, user, ts=at, json=content)["event_id"]

    def wait_for_bot(self, user: str, room_id: str) -> None:
        deadline = time.monotonic() + JOIN_SECONDS
        path = f"/rooms/{quote(room_id)}/joined_members"
        while BOT not in self.request("GET", path, user)["joined"]:
            if time.monotonic() > deadline:
                raise TimeoutError("The bot didn't join. Is circle-backend running?")
            time.sleep(1)


def seed(family: Family, store: Scores) -> None:
    now = datetime.now(IST)
    # Keep today's daily run from sending the nudges before they are shown
    store.set_setting("nudged_on", now.date().isoformat())
    old = {room_id for user in NAMES for room_id in family.leave_all(user)}
    for event_id, _ in store.all_events():
        if event_id.split("|")[0] in old:
            store.delete_event(event_id)

    for user, name in NAMES.items():
        path = f"/profile/{quote(user_id(user))}/displayname"
        family.request("PUT", path, user, json={"displayname": name})

    first, *others = NAMES
    group = family.request("POST", "/createRoom", first, json={
        "preset": "private_chat", "name": GROUP,
        "invite": [*map(user_id, others), BOT],
    })["room_id"]  # fmt: skip
    for user in others:
        family.request("POST", f"/join/{quote(group)}", user, json={})
    family.wait_for_bot(first, group)

    sent: dict[int, str] = {}
    lines = timeline(now)
    for line in lines:
        if line.reaction_to is not None:
            kind, content = "m.reaction", {"m.relates_to": {
                "rel_type": "m.annotation", "event_id": sent[line.reaction_to], "key": "❤️"}}  # fmt: skip
        else:
            kind, content = "m.room.message", {"msgtype": "m.text", "body": line.text}
            if line.reply_to is not None:
                reply = {"event_id": sent[line.reply_to]}
                content["m.relates_to"] = {"m.in_reply_to": reply}
        sent[line.key] = family.send(line.user, group, kind, content, line.at)

    title, description, days = TRIP
    trip = now + timedelta(days=days)
    family.request("PUT", f"/rooms/{quote(group)}/state/{EVENT}/goa", first, json={
        "title": title, "description": description,
        "day": trip.day, "month": trip.month, "year": trip.year, "yearly": False,
    })  # fmt: skip

    # Everyone turns nudges on, in a private chat with the bot, as the app does
    for user in NAMES:
        chat = family.request("POST", "/createRoom", user, json={
            "preset": "trusted_private_chat", "is_direct": True, "invite": [BOT],
            "creation_content": {"type": ROOM_TYPE},
        })["room_id"]  # fmt: skip
        direct = f"/user/{quote(user_id(user))}/account_data/m.direct"
        family.request("PUT", direct, user, json={BOT: [chat]})
        family.wait_for_bot(user, chat)
        setting = {"enabled": True, "language": "en"}
        family.request("PUT", f"/rooms/{quote(chat)}/state/{SETTING}/", user, json=setting)
    print(f"Made \"{GROUP}\" with {len(lines)} messages and reactions.")


def nudge(bot: MatrixBot, store: Scores) -> None:
    store.clear_nudged([user_id(user) for user in NAMES])  # so it can be shown again
    sarvam = Sarvam()
    events = Events(store, sarvam.chat)
    nudges = Nudges(store, events, partial(sarvam.chat, temperature=0.4))
    print(f"Sent {nudges.run(bot)} nudges")


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(name)s %(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)
    homeserver = os.environ.get("HOMESERVER_URL", "http://synapse:8008")
    store = Scores(os.environ.get("DATABASE_PATH", "/data/circle.db"))
    if sys.argv[1:] == ["seed"] and os.environ.get("DEMO_TOKEN"):
        seed(Family(homeserver, os.environ["DEMO_TOKEN"]), store)
    elif sys.argv[1:] == ["nudge"]:
        bot = MatrixBot(homeserver, "circle-bot", os.environ["CIRCLE_BOT_PASSWORD"], store)
        bot.login("CIRCLEDEMO")  # its own device, so the running bot stays signed in
        nudge(bot, store)
    else:
        sys.exit("Run ./scripts/demo.sh")


if __name__ == "__main__":
    main()
