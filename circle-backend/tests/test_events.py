import secrets
from datetime import date, datetime

import pytest

from events import EVENT, Events, clean_event, is_on, join_names, plain_text, tidy
from scores import IST, Scores

RAM, SHYAM, PRIYA = "@ram:x", "@shyam:x", "@priya:x"
FAMILY = "!family"
TODAY = date(2026, 12, 27)


def details(**more):
    return {"title": "Our anniversary", "day": 27, "month": 12, "year": 2023, "yearly": True, **more}


class FakeBot:
    def __init__(self):
        self.rooms = {"!ram": [RAM], "!shyam": [SHYAM], FAMILY: [RAM, SHYAM]}
        self.sent, self.state = [], {}

    def members(self, room_id):
        return dict.fromkeys(self.rooms[room_id])

    def room_type(self, room_id):
        return None if room_id in (FAMILY, "!strangers") else "circle.events"

    def is_in_room(self, room_id, user_id):
        return user_id in self.rooms[room_id]

    def create_chat(self, user_id, room_type):
        self.rooms[f"!new-{user_id}"] = [user_id]
        return f"!new-{user_id}"

    def display_name(self, user_id):
        return user_id[1:-2].title()

    def send(self, room_id, content):
        self.sent.append((room_id, content["body"]))

    def set_state(self, room_id, event_type, state_key, content):
        self.state[room_id, state_key] = content


class World:
    def __init__(self, path):
        self.bot, self.hour, self.reply, self.prompts = FakeBot(), 10, None, []
        self.events = Events(Scores(path), self.write_text, self.now)
        self.events.store.set_chat(RAM, "!ram")
        self.events.store.set_chat(SHYAM, "!shyam")

    def now(self):
        return datetime(2026, 12, 27, self.hour, tzinfo=IST)

    def write_text(self, prompt):
        self.prompts.append(prompt)
        if self.reply is None:
            raise RuntimeError("down")
        return self.reply

    def write(self, user, content, room=None, event_id="e1", matrix_id=None):
        event = {
            "type": EVENT, "sender": user, "state_key": event_id, "content": content,
            "event_id": matrix_id or secrets.token_hex(8),
        }  # fmt: skip
        self.events.on_event(self.bot, room or f"!{user[1:-2]}", event)

    def accept(self, user):
        self.write(user, {**self.bot.state[f"!{user[1:-2]}", "e1"], "accepted": [user]})

    def tick(self):
        """Returns what is sent on the day."""
        self.bot.sent.clear()
        for _ in range(2):  # the second time, everyone was told already
            self.events.next_check = 0
            self.events.on_tick(self.bot)
        return dict(self.bot.sent)


@pytest.fixture
def world(tmp_path):
    return World(str(tmp_path / "t.db"))


def test_dates():
    leap = clean_event(details(day=29, month=2, year=2024), RAM)
    assert is_on(leap, date(2028, 2, 29)) and not is_on(leap, date(2028, 2, 28))
    assert is_on(leap, date(2027, 2, 28))
    once = clean_event(details(yearly=False), RAM)
    assert is_on(once, date(2023, 12, 27)) and not is_on(once, TODAY)
    assert not is_on(clean_event(details(year=2030), RAM), TODAY)


def test_bad_events_are_refused():
    for bad in ({}, details(title=" "), details(month=13), details(day=30, month=2), details(day="1")):
        assert clean_event(bad, RAM) is None
    event = clean_event(details(people=[1, "@a:evil", PRIYA, PRIYA], groups="x", owner=PRIYA), RAM)
    assert (event["people"], event["groups"], event["owner"]) == ([PRIYA], [], RAM)


def test_names():
    assert join_names(["Ram"]) == "Ram"
    assert join_names(["Ram", "Shyam", "Priya"]) == "Ram, Shyam and Priya"


def test_group_and_person_are_told_once(world):
    world.write(RAM, details(groups=[FAMILY], people=[SHYAM, PRIYA]))
    sent = world.tick()
    # Ram and Shyam are in the group, so only Priya gets a message of her own
    assert list(sent) == [FAMILY, f"!new-{PRIYA}"] and len(world.bot.sent) == 2
    assert len(world.prompts) == 1


def test_not_before_nine(world):
    world.hour = 8
    world.write(RAM, details())
    assert world.tick() == {}


def test_nobody_is_told_before_everyone_accepted(world):
    world.write(RAM, details(groups=[FAMILY], people=[PRIYA], **{"with": [SHYAM]}))
    assert "Ram invited you to an event: Our anniversary, on 27 December." in dict(world.bot.sent)["!shyam"]
    assert world.tick() == {"!ram": "Reminder: Our anniversary is today."}
    world.accept(SHYAM)
    assert ("!ram", "Shyam accepted your event: Our anniversary") in world.bot.sent
    assert world.bot.state["!ram", "e1"]["accepted"] == [SHYAM]
    sent = world.tick()
    assert list(sent) == [FAMILY, f"!new-{PRIYA}"] and "Ram and Shyam" in sent[FAMILY]


def test_declining(world):
    world.write(RAM, details(groups=[FAMILY], **{"with": [SHYAM]}))
    world.write(SHYAM, {})
    assert ("!ram", "Shyam declined your event: Our anniversary") in world.bot.sent
    assert world.bot.state["!ram", "e1"]["declined"] == [SHYAM]
    assert FAMILY not in world.tick()
    world.write(SHYAM, details(accepted=[SHYAM], **{"with": [SHYAM]}))  # too late
    assert world.events.find("e1")["accepted"] == []
    world.write(RAM, details(groups=[FAMILY]))  # Ram goes on alone
    assert FAMILY in world.tick()


def test_nobody_can_accept_for_others(world):
    world.write(RAM, details(accepted=[SHYAM], **{"with": [SHYAM]}))
    assert world.events.find("e1")["accepted"] == []
    world.write(SHYAM, details(title="Mine", accepted=[SHYAM], **{"with": [SHYAM, PRIYA]}))
    event = world.events.find("e1")
    assert (event["title"], event["with"], event["accepted"]) == ("Our anniversary", [SHYAM], [SHYAM])


def test_partner_can_change_and_remove_it_after_accepting(world):
    world.write(RAM, details(**{"with": [SHYAM]}))
    world.write(SHYAM, details(title="Our day", **{"with": [SHYAM]}))
    assert world.events.find("e1")["title"] == "Our anniversary"
    world.accept(SHYAM)
    world.write(SHYAM, details(title="Our day", **{"with": [SHYAM]}))
    assert world.bot.state["!ram", "e1"]["title"] == "Our day"
    world.write(SHYAM, {})
    assert world.bot.state["!ram", "e1"] == {} and world.events.find("e1") is None


def test_someone_who_is_taken_off_loses_access(world):
    world.write(RAM, details(**{"with": [SHYAM]}))
    world.write(RAM, details())
    assert world.bot.state["!shyam", "e1"] == {}
    world.write(SHYAM, details(title="Mine"))
    assert world.events.find("e1")["title"] == "Our anniversary"


def test_an_old_change_does_not_come_back(world):
    world.write(RAM, details(title="Old"), matrix_id="$1")
    world.write(RAM, details(title="New"), matrix_id="$2")
    world.write(RAM, details(title="Old"), matrix_id="$1")
    assert world.events.find("e1")["title"] == "New"


def test_group_events(world):
    world.write(RAM, details(title="Family lunch", description="At 1 pm"), FAMILY)
    assert world.events.store.all_events()[0][0] == "!family|e1"
    assert world.tick() == {FAMILY: "Today: Family lunch. At 1 pm"}
    world.write(RAM, {}, FAMILY)
    assert world.events.store.all_events() == []


def test_cannot_notify_a_group_you_are_not_in(world):
    world.bot.rooms["!strangers"] = [PRIYA]
    world.write(RAM, details(groups=["!strangers"]))
    assert list(world.tick()) == ["!ram"]


def test_birthday(world):
    world.write(RAM, details(birthday=True, groups=[FAMILY], **{"with": [SHYAM]}))
    assert world.tick() == {
        FAMILY: "Today is Ram's birthday. Send your wishes!", "!ram": "Happy birthday, Ram!"
    }  # fmt: skip
    assert "year(s) ago" not in world.prompts[0]


def test_the_model_writes_the_message(world):
    world.reply = '"Three years already! Congratulations, Ram \U0001f389"'
    world.write(RAM, details(description="Dinner at home", groups=[FAMILY]))
    assert world.tick()[FAMILY] == "Three years already! Congratulations, Ram"
    prompt = world.prompts[0]
    assert "Dinner at home" in prompt and "It first happened 3 year(s) ago." in prompt


def test_an_event_can_be_about_someone_else(world):
    world.reply = "Today is Fifi's birthday! Happy birthday to the best dog!"
    world.write(RAM, details(title="fifis birthday", description="my dogs birthday", groups=[FAMILY]))
    assert world.tick()[FAMILY] == world.reply  # fine without the name of who added it
    assert "Description: my dogs birthday\nAdded by: Ram\n" in world.prompts[0]


@pytest.mark.parametrize("reply", ["", "Congratulations to both of you!", "Ram Shyam " * 200])
def test_unusable_messages(world, reply):
    world.reply = reply
    world.write(RAM, details(groups=[FAMILY], **{"with": [SHYAM]}))
    world.accept(SHYAM)
    assert world.tick()[FAMILY] == "Today is a special day for Ram and Shyam: Our anniversary."


def test_tidy_keeps_indian_scripts():
    assert tidy("राम और श्याम को सालगिरह मुबारक! \u2764\ufe0f") == "राम और श्याम को सालगिरह मुबारक!"
    assert tidy("अ\u200dब") == "अ\u200dब"  # joiners change how letters look


def test_events_from_before_invitations(world):
    old = {k: v for k, v in clean_event(details(**{"with": [SHYAM]}), RAM).items()
           if k not in ("description", "accepted", "declined")}  # fmt: skip
    world.events.store.save_event("e1", old)
    assert world.tick() == {"!ram": "Reminder: Our anniversary is today."}
    world.write(SHYAM, details(accepted=[SHYAM], **{"with": [SHYAM]}))
    assert world.events.find("e1")["accepted"] == [SHYAM]


def test_plain_text():
    event = clean_event(details(description="Dinner at 8"), RAM)
    text = "Today is a special day for Ram and Shyam: Our anniversary. Dinner at 8"
    assert plain_text(event, ["Ram", "Shyam"]) == text
    assert plain_text(event, ["Ram"]) == "Ram added an event for today: Our anniversary. Dinner at 8"
