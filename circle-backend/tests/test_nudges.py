from datetime import datetime, timedelta

import pytest

from engagement import Activity, Nudge, assess, connections, load_config, pick, presence
from events import Events
from nudges import Nudges, compose, parse
from sample_family import NAMES, timeline
from scores import IST, Scores

NOW = datetime(2026, 12, 29, 12, tzinfo=IST)
DADI, MEERA, KABIR, BOT = "@dadi:x", "@meera:x", "@kabir:x", "@bot:x"
MEMBERS = [DADI, MEERA, KABIR]
EVERYONE = set(MEMBERS)


def ago(days, hours=0):
    return NOW - timedelta(days=days, hours=hours)


def family(dadi_stops=8):
    """Five weeks of daily talk. Dadi and Meera reply to each other, then Dadi stops."""
    activities = []
    for day in range(34, -1, -1):
        activities.append(Activity(MEERA, ago(day, 2), "text", text=f"lunch {day}"))
        if day >= dadi_stops:
            activities.append(Activity(DADI, ago(day, 1.9), "reply", to=(MEERA,), text="haan"))
        activities.append(Activity(KABIR, ago(day, 0.1), "text"))
    return activities


def test_presence_is_against_their_own_usual():
    config = load_config()
    result = presence([a for a in family() if a.user == DADI], NOW, config)
    assert result["ratio"] == 0 and result["usual"] == pytest.approx(21, abs=0.5)
    assert result["days_since"] == 8
    # Too new to judge
    assert presence([Activity(DADI, ago(10), "text")], NOW, config)["ratio"] is None
    # Barely wrote before
    assert presence([Activity(DADI, ago(30), "text")], NOW, config)["ratio"] is None


def test_a_burst_is_capped():
    burst = [Activity(DADI, ago(1), "text")] * 100
    assert presence(burst, NOW, load_config())["score"] == 10


def test_replies_connect_more_than_being_there():
    ties = connections(family(), ago(7), load_config())[DADI]
    assert ties[MEERA] > 10 * ties.get(KABIR, 0)


def test_the_quiet_person_and_their_closest_are_nudged():
    result = assess(family(), MEMBERS, EVERYONE, NOW, load_config({"friends": 1}))
    assert result["people"][DADI]["quiet"] and not result["people"][MEERA]["quiet"]
    assert result["nudges"] == [Nudge(DADI, "quiet"), Nudge(MEERA, "friend", DADI)]


def test_only_people_who_opted_in():
    config = load_config()
    assert assess(family(), MEMBERS, {MEERA}, NOW, config)["nudges"] == []
    assert assess(family(), MEMBERS, {DADI}, NOW, config)["nudges"] == [Nudge(DADI, "quiet")]


def test_a_quiet_group():
    stopped = [a for a in family() if a.at < ago(7)]
    stopped += [Activity(MEERA, ago(1), "text")]
    result = assess(stopped, MEMBERS, {MEERA}, NOW, load_config({"quiet_below": 0.01}))
    assert result["group"]["quiet"] and result["nudges"] == [Nudge(MEERA, "group")]


def test_one_nudge_each_in_a_while():
    nudges = [("a", Nudge(MEERA, "group")), ("b", Nudge(MEERA, "friend", DADI))]
    config = load_config()
    assert pick(nudges, {}, NOW, config) == [nudges[1]]
    assert pick(nudges, {MEERA: ago(3)}, NOW, config) == []
    assert pick(nudges, {MEERA: ago(7)}, NOW, config) == [nudges[1]]


def test_config_overrides_only_known_numbers():
    config = load_config({"friends": 1, "weights": {}, "quiet_below": "x", "nope": 1})
    assert config["friends"] == 1 and config["weights"]["text"] == 2
    assert config["quiet_below"] == 0.4 and "nope" not in config


def event(sender, content, kind="m.room.message", event_id="$2", at=NOW):
    return {
        "type": kind, "sender": sender, "content": content, "event_id": event_id,
        "origin_server_ts": at.timestamp() * 1000,
    }  # fmt: skip


def test_parse():
    senders = {"$1": MEERA}
    reply = parse(event(DADI, {
        "msgtype": "m.text", "body": "> <@meera:x> lunch?\n\nhaan",
        "m.relates_to": {"m.in_reply_to": {"event_id": "$1"}},
    }), senders)  # fmt: skip
    assert (reply.kind, reply.to, reply.text) == ("reply", (MEERA,), "haan")
    reaction = parse(event(DADI, {"m.relates_to": {"event_id": "$1"}}, "m.reaction"), senders)
    assert (reaction.kind, reaction.to) == ("reaction", (MEERA,))
    attempt = {"circle.challenge": {"type": "attempt"}}
    assert parse(event(DADI, attempt, "circle.challenge"), {}).kind == "game"
    edit = {"msgtype": "m.text", "body": "* x", "m.relates_to": {"rel_type": "m.replace"}}
    assert parse(event(DADI, edit), {}) is None
    assert parse(event(DADI, {}), {}) is None


def test_compose_falls_back():
    args = ("friend", "Meera", "Dadi", "Family", [], "", "en")
    assert compose(*args, write=lambda _: "Ask Dadi about the pickle.").startswith("Ask Dadi")
    assert "Dadi" in compose(*args, write=lambda _: "Say hi to someone.")

    def down(_):
        raise RuntimeError

    assert "Dadi" in compose(*args, write=down)


class FakeBot:
    user_id = BOT

    def __init__(self):
        self.sent = []
        self.history = [
            event(a.user, {"msgtype": "m.text", "body": a.text or "hi"}, at=a.at, event_id=f"${i}")
            for i, a in enumerate(family())
        ]

    def joined_rooms(self):
        return ["!family", "!dadi"]

    def room_type(self, room_id):
        return None if room_id == "!family" else "circle.events"

    def members(self, room_id):
        users = MEMBERS if room_id == "!family" else [DADI]
        return {u: {"display_name": u[1:-2].title()} for u in users}

    def group_info(self, room_id):
        return "Family", 3

    def is_in_room(self, room_id, user_id):
        return True

    def create_chat(self, user_id, room_type):
        return f"!new-{user_id}"

    def request(self, method, path, **kwargs):
        return {"chunk": self.history[::-1]}

    def send(self, room_id, content):
        self.sent.append((room_id, content))


def test_opting_in_and_being_nudged_once_a_day(tmp_path):
    store, bot = Scores(str(tmp_path / "t.db")), FakeBot()
    nudges = Nudges(store, Events(store), now=lambda: NOW)
    setting = {
        "type": "circle.nudges", "sender": DADI, "event_id": "$s",
        "content": {"enabled": True, "language": "hi"},
    }  # fmt: skip
    nudges.on_setting(bot, "!family", setting)  # not their private chat
    assert store.optins() == {}
    nudges.on_setting(bot, "!dadi", {**setting, "event_id": "$t"})
    assert store.optins() == {DADI: "hi"}

    nudges.on_tick(bot)
    nudges.on_tick(bot)
    assert [room for room, _ in bot.sent] == ["!dadi"]
    assert bot.sent[0][1]["circle.nudge"]["kind"] == "quiet"
    assert nudges.run(bot) == 0  # too soon for another

    nudges.on_setting(bot, "!dadi", {**setting, "event_id": "$u", "content": {}})
    assert store.optins() == {}


@pytest.mark.parametrize("hour", [0, 9, 15, 23])
def test_the_demo_story(hour):
    """What gets shown on stage: Dadi fades, and the two closest are asked to check in."""
    now = NOW.replace(hour=hour)
    lines = timeline(now)
    activities = []
    for line in lines:
        other = line.reply_to if line.reply_to is not None else line.reaction_to
        kind = "reaction" if line.reaction_to is not None else "text" if other is None else "reply"
        to = () if other is None else (lines[other].user,)
        activities.append(Activity(line.user, line.at, kind, to=to))
    result = assess(activities, list(NAMES), set(NAMES), now, load_config())
    assert result["nudges"][0] == Nudge("dadi", "quiet")
    assert {(n.to, n.kind, n.about) for n in result["nudges"][1:]} == {
        ("meera", "friend", "dadi"), ("kabir", "friend", "dadi"),
    }  # fmt: skip
    assert max(line.at for line in lines) < now
