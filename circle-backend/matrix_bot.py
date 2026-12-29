"""A small Matrix client: logs in to Synapse, reads what the app sends, sends replies."""

import json
import logging
import time
import uuid
from urllib.parse import quote

import httpx

log = logging.getLogger("matrix")
# The type of events between challenge screens and the bot, and the field with their data
ACTIVITY = "circle.challenge"
EVENT = "circle.event"  # see events.py
STATE_TYPES = (EVENT, "circle.nudges")  # what people change in the app, see nudges.py
MAX_FILE_BYTES = 10 * 1024 * 1024
ENCRYPTED_NOTICE = (
    "Hi! This group is encrypted, so I can't read its messages. "
    "Please invite me to a group without encryption."
)


class MatrixBot:
    def __init__(self, homeserver: str, username: str, password: str, store):
        self.http = httpx.Client(base_url=homeserver, timeout=60)
        self.username = username
        self.password = password
        self.store = store
        self.user_id = ""

    def request(self, method: str, path: str, **kwargs) -> dict:
        """Calls Synapse, waiting and retrying when it says we are sending too fast."""
        for _ in range(5):
            response = self.http.request(method, path, **kwargs)
            if response.status_code != 429:
                break
            time.sleep(response.json().get("retry_after_ms", 2000) / 1000 + 0.1)
        response.raise_for_status()
        return response.json()

    def login(self, device_id: str = "CIRCLEBOT") -> None:
        data = self.request("POST", "/_matrix/client/v3/login", json={
            "type": "m.login.password",
            "identifier": {"type": "m.id.user", "user": self.username},
            "password": self.password,
            "device_id": device_id,
        })  # fmt: skip
        self.user_id = data["user_id"]
        self.http.headers["Authorization"] = f"Bearer {data['access_token']}"
        log.info("Logged in as %s", self.user_id)

    def display_name(self, user_id: str) -> str:
        try:
            profile = self.request("GET", f"/_matrix/client/v3/profile/{quote(user_id)}")
            return profile.get("displayname") or user_id
        except httpx.HTTPError:
            return user_id

    def members(self, room_id: str) -> dict:
        """The people in a room, without the bot."""
        path = f"/_matrix/client/v3/rooms/{quote(room_id)}/joined_members"
        joined = self.request("GET", path)["joined"]
        return {user: info for user, info in joined.items() if user != self.user_id}

    def joined_rooms(self) -> list[str]:
        return self.request("GET", "/_matrix/client/v3/joined_rooms")["joined_rooms"]

    def room_type(self, room_id: str) -> str | None:
        path = f"/_matrix/client/v3/rooms/{quote(room_id)}/state/m.room.create"
        return self.request("GET", path).get("type")

    def is_in_room(self, room_id: str, user_id: str) -> bool:
        """Also true for someone who was invited and didn't answer yet."""
        path = f"/_matrix/client/v3/rooms/{quote(room_id)}/state/m.room.member/{quote(user_id)}"
        try:
            return self.request("GET", path).get("membership") in ("join", "invite")
        except httpx.HTTPStatusError as error:
            if error.response.status_code in (403, 404):
                return False
            raise

    def create_chat(self, user_id: str, room_type: str) -> str:
        """A private chat in which both may change the room state."""
        return self.request("POST", "/_matrix/client/v3/createRoom", json={
            "preset": "trusted_private_chat",
            "is_direct": True,
            "invite": [user_id],
            "creation_content": {"type": room_type},
        })["room_id"]  # fmt: skip

    def set_state(self, room_id: str, event_type: str, state_key: str, content: dict) -> None:
        room = f"/_matrix/client/v3/rooms/{quote(room_id)}"
        self.request("PUT", f"{room}/state/{event_type}/{quote(state_key, safe='')}", json=content)

    def group_info(self, room_id: str) -> tuple[str, int]:
        """The group's name and how many people are in it, without the bot."""
        room = f"/_matrix/client/v3/rooms/{quote(room_id)}"
        try:
            name = self.request("GET", f"{room}/state/m.room.name").get("name")
        except httpx.HTTPStatusError as error:
            if error.response.status_code != 404:
                raise
            name = None
        members = self.request("GET", f"{room}/joined_members")["joined"]
        name = " ".join(str(name or "").split())[:40] or "Unnamed group"
        return name, len(members.keys() - {self.user_id})

    def send(self, room_id: str, content: dict, event_type: str = "m.room.message") -> None:
        path = f"/_matrix/client/v3/rooms/{quote(room_id)}/send/{event_type}/{uuid.uuid4().hex}"
        self.request("PUT", path, json=content)

    def send_text(self, room_id: str, text: str, data: dict | None = None) -> None:
        """A normal chat message, which notifies the group."""
        content: dict = {"msgtype": "m.text", "body": text}
        if data:
            content[ACTIVITY] = data
        self.send(room_id, content)

    def send_activity(self, room_id: str, data: dict, **content) -> None:
        """Something only challenge screens see: it is not in the chat and notifies nobody."""
        self.send(room_id, {ACTIVITY: data, **content}, ACTIVITY)

    def upload(self, data: bytes, name: str, mimetype: str) -> str:
        return self.request(
            "POST", "/_matrix/media/v3/upload",
            params={"filename": name}, content=data, headers={"Content-Type": mimetype},
        )["content_uri"]  # fmt: skip

    def download(self, mxc_url: str) -> bytes:
        server, media_id = mxc_url.removeprefix("mxc://").split("/", 1)
        path = f"/_matrix/client/v1/media/download/{quote(server)}/{quote(media_id, safe='')}"
        with self.http.stream("GET", path) as response:
            response.raise_for_status()
            data = b""
            for chunk in response.iter_bytes():
                data += chunk
                if len(data) > MAX_FILE_BYTES:
                    raise ValueError("Voice note is too large")
        return data

    def accept_invite(self, room_id: str, invite: dict) -> None:
        """Joins only when invited by someone on our own server."""
        events = invite.get("invite_state", {}).get("events", [])
        inviter = next(
            (e["sender"] for e in events
             if e["type"] == "m.room.member" and e.get("state_key") == self.user_id), ""
        )  # fmt: skip
        if inviter.split(":", 1)[-1] != self.user_id.split(":", 1)[-1]:
            log.warning("Ignored invite to %s from %s", room_id, inviter)
            return
        self.request("POST", f"/_matrix/client/v3/join/{quote(room_id)}", json={})
        log.info("Joined %s", room_id)
        try:
            self.request(
                "GET", f"/_matrix/client/v3/rooms/{quote(room_id)}/state/m.room.encryption"
            )
            self.send_text(room_id, ENCRYPTED_NOTICE)
        except httpx.HTTPStatusError as error:
            if error.response.status_code != 404:
                raise

    def sync_once(self, on_activity, on_event, timeout_ms: int = 30000) -> None:
        since = self.store.get_setting("next_batch")
        params = {
            "timeout": timeout_ms if since else 0,
            "filter": json.dumps({"room": {"timeline": {"limit": 50, "types": [ACTIVITY, *STATE_TYPES]}}}),
        }  # fmt: skip
        if since:
            params["since"] = since
        data = self.request("GET", "/_matrix/client/v3/sync", params=params)

        rooms = data.get("rooms", {})
        for room_id, invite in rooms.get("invite", {}).items():
            try:
                self.accept_invite(room_id, invite)
            except httpx.HTTPError:
                log.exception("Could not join %s", room_id)
        for room_id, room in rooms.get("join", {}).items():
            # An event can also be part of the state, e.g. in a chat we just joined
            for event in [
                *(e for e in room.get("state", {}).get("events", []) if e["type"] in STATE_TYPES),
                *room.get("timeline", {}).get("events", []),
            ]:
                if event["sender"] == self.user_id:
                    continue
                try:
                    if event["type"] in STATE_TYPES:
                        on_event(self, room_id, event)
                    elif since:  # on the very first run, skip old messages
                        on_activity(self, room_id, event)
                except Exception:
                    log.exception("Could not handle %s", event["event_id"])
        self.store.set_setting("next_batch", data["next_batch"])

    def run(self, on_activity, on_event, on_tick) -> None:
        """`on_tick` runs after each sync, so at least every 30 seconds."""
        while True:
            try:
                self.sync_once(on_activity, on_event)
                on_tick(self)
            except httpx.HTTPStatusError as error:
                if error.response.status_code == 401:
                    raise  # logged out: let Docker restart us, which logs in again
                log.warning("Synapse error, retrying: %s", error)
                time.sleep(5)
            except httpx.HTTPError as error:
                log.warning("Synapse is not reachable, retrying: %s", error)
                time.sleep(5)
