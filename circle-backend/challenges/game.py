"""What all challenges have in common: rounds, tries, scores, sharing and group battles.

Each challenge is a subclass of `Game`, with its screen in challenges/ of the repo.
Everything happens on that screen. The group chat only gets one message when a new round
is released.
"""

import logging
import secrets
import time
import unicodedata
from dataclasses import dataclass, field

import httpx

log = logging.getLogger("challenges")

CHALLENGE_SECONDS = 24 * 60 * 60
MAX_REQUEST_AGE = 10 * 60  # seconds. Older requests are from before the bot was here

MAX_BATTLE_GROUPS = 10
COUNTED_PLAYERS = 3  # a group's score is the average of its best players
CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"  # without 0/O and 1/I/L, which look alike

# As in challenges/index.json
TITLES = {
    "tongue-twister": "Tongue Twister",
    "name-it": "Name It",
    "quick-quiz": "Quick Quiz",
}

# What the bot says on the screens. The screens show it in the player's language, from
# challenges/sdk/strings/, which has the same English texts.
TEXTS = {
    "perfect": "Perfect!",
    "great": "Great!",
    "good-try": "Good try!",
    "keep-going": "Keep going!",
    "twisted": "Tongue twisted!",
    "no-words": "I couldn't hear any words. Please try again.",
    "cannot-check": "Sorry, I couldn't check that one. Please try again.",
    "over": "This challenge is over.",
    "no-tries": "You have no tries left for this one.",
    "other-group": "You're already playing for another group in this battle.",
    "not-available": "This challenge isn't available any more.",
    "unknown-code": "I don't know that battle code. Please check it and try again.",
    "other-game": "That code is for {game}. Please enter it on that page.",
    "battle-over": "That battle is already over. You can start a new one.",
    "already-in": "This group is already in that battle.",
    "battle-full": "That battle is full ({groups} groups).",
    "joined": "{group} joined the battle!",
    "other-language": "No tongue twister in that language right now, so here's another one.",
    "not-ready": "The questions aren't ready yet. Whoever runs Circle has to make them first.",
}


def say(key: str, **values) -> dict:
    """A text for the screens: in English, and what is needed to translate it."""
    return {"text": TEXTS[key].format(**values), "say": key, "values": values}


# name: (Sarvam language code, first and last letter of its script)
LANGUAGES = {
    "hindi": ("hi-IN", "\u0900", "\u097f"),
    "marathi": ("mr-IN", "\u0900", "\u097f"),
    "bengali": ("bn-IN", "\u0980", "\u09ff"),
    "punjabi": ("pa-IN", "\u0a00", "\u0a7f"),
    "gujarati": ("gu-IN", "\u0a80", "\u0aff"),
    "tamil": ("ta-IN", "\u0b80", "\u0bff"),
    "telugu": ("te-IN", "\u0c00", "\u0c7f"),
    "kannada": ("kn-IN", "\u0c80", "\u0cff"),
    "malayalam": ("ml-IN", "\u0d00", "\u0d7f"),
    "english": ("en-IN", "A", "z"),
}


class Refused(Exception):
    """Something can't be done, for example scoring a try. The player sees the text for `key`."""

    def __init__(self, key: str):
        super().__init__(TEXTS[key])
        self.key = key


@dataclass
class Result:
    points: int  # 0 to 100, so that all games count the same
    comment: str  # a key of TEXTS
    details: dict = field(default_factory=dict)  # more for the player's screen


def normalize(text: str) -> str:
    """Keeps only what matters for sound, so spelling and punctuation don't cost points."""
    text = unicodedata.normalize("NFD", text.casefold())
    text = text.replace("\u093c", "").replace("\u0901", "\u0902")  # nukta, chandrabindu
    return "".join(c for c in text if unicodedata.category(c)[0] in "LMN")


def is_in_script(text: str, language: str) -> bool:
    """Whether every letter belongs to the language's script."""
    _, first, last = LANGUAGES[language]
    letters = [c for c in text if unicodedata.category(c)[0] == "L"]
    return bool(letters) and all(first <= c <= last for c in letters)


def rank_groups(groups: list[dict]) -> tuple[list[dict], int]:
    """Sorts groups by the average of their best players.

    Each group has `members` and `best`, its players' best scores, highest first.
    Every group is judged on the same number of players: three, or fewer when a
    group is smaller. Missing players count as 0. Also returns that number.
    """
    counted = max(1, min(COUNTED_PLAYERS, *(group["members"] for group in groups)))
    ranked = sorted(groups, key=lambda group: -sum(group["best"][:counted]))
    rows: list[dict] = []
    for i, group in enumerate(ranked):
        total = sum(group["best"][:counted])
        tied = i > 0 and total == sum(ranked[i - 1]["best"][:counted])
        rows.append({
            "place": rows[-1]["place"] if tied else i + 1,
            "name": group["name"],
            "points": round(total / counted),
            "players": min(counted, len(group["best"])),
            "room_id": group["room_id"],
        })  # fmt: skip
    return rows, counted


class Game:
    id = ""  # the folder in challenges/
    goal = ""  # one short sentence for the message in the group
    max_tries = 1
    has_language = False  # whether a round is in one language, or in all

    def __init__(self, sarvam, scores):
        self.sarvam = sarvam
        self.scores = scores
        self.changed_battles: set[int] = set()

    # What each game decides for itself

    def create(self, language: str, recent: list[str]) -> tuple[str, str]:
        """Returns (text, language) of a new round. `recent` are the group's last texts.

        Without `has_language`, the language is empty."""
        raise NotImplementedError

    def public(self, text: str) -> dict:
        """What the screens may know about the round."""
        return {"text": text}

    def after_start(self, bot, room_id: str, challenge) -> None:
        """Runs when the round is on the screens."""

    def judge(self, bot, challenge, event: dict) -> Result:
        """Scores one try. May raise `Refused`."""
        raise NotImplementedError

    # The same for all

    def data(self, kind: str, **fields) -> dict:
        """The data that this game's screen understands."""
        return {"challenge": self.id, "type": kind, **fields}

    def notify(self, bot, room_id: str, user: str | None, key: str, **values) -> None:
        """Shows a short notice on the challenge screen. With `user`, only on that person's."""
        bot.send_activity(room_id, self.data("notice", user=user, **say(key, **values)))

    def hear(self, bot, event: dict, language: str, seconds: int) -> str:
        """The words of a voice note."""
        audio = bot.download(event["content"]["url"])
        heard = self.sarvam.transcribe(audio, LANGUAGES[language][0], seconds)
        if not heard:
            raise Refused("no-words")
        return heard

    def on_activity(self, bot, room_id: str, event: dict) -> None:
        data = event.get("content", {}).get("circle.challenge")
        if not isinstance(data, dict) or data.get("challenge") != self.id:
            return
        kind, code, user_id = data.get("type"), str(data.get("code") or ""), event["sender"]
        if kind == "attempt":
            self.score_attempt(bot, room_id, event, code)
            return
        if kind == "begin":
            self.begin(bot, room_id, event, code)
            return
        if time.time() - event.get("origin_server_ts", 0) / 1000 > MAX_REQUEST_AGE:
            return
        if kind in ("start", "battle"):
            language = str(data.get("language", "hindi"))
            if language in LANGUAGES:
                self.start(bot, room_id, language, is_battle=kind == "battle")
        elif kind == "join":
            self.join_battle(bot, room_id, code, user_id)
        elif kind == "open":
            self.open_shared(bot, room_id, code, user_id)
        elif kind == "hello":
            self.send_state(bot, room_id, code, user_id)

    def start(self, bot, room_id: str, wanted: str, is_battle: bool = False) -> None:
        try:
            text, language = self.create(wanted, self.scores.recent_texts(room_id, self.id))
        except Refused as refused:
            self.notify(bot, room_id, None, refused.key)
            return
        code = "".join(secrets.choice(CODE_LETTERS) for _ in range(6))
        now = time.time()
        if is_battle:
            battle = self.scores.create_battle(code, self.id, text, language, now)
            self.enter_battle(bot, room_id, battle)
        else:
            challenge = self.scores.start_challenge(room_id, code, self.id, text, language, now)
            self.show_challenge(bot, room_id, challenge)
            self.release(bot, room_id, challenge)
            self.after_start(bot, room_id, challenge)
        if self.has_language and language != wanted:
            self.notify(bot, room_id, None, "other-language")

    def round_data(self, challenge) -> dict:
        return {
            "code": challenge["code"],
            "language": challenge["language"],
            "ends_at": round((challenge["started_at"] + CHALLENGE_SECONDS) * 1000),
            **self.public(challenge["text"]),
        }

    def show_challenge(self, bot, room_id: str, challenge, **fields) -> None:
        """Puts a round on the group's challenge screens."""
        bot.send_activity(room_id, self.data("started", **self.round_data(challenge), **fields))

    def release(self, bot, room_id: str, challenge, is_battle: bool = False) -> None:
        """Tells the group about a new round. The app adds a button that opens it."""
        title = "Group battle" if is_battle else "New challenge"
        goal = "Your score counts for this group." if is_battle else self.goal
        language = f" in {challenge['language'].title()}" if self.has_language else ""
        bot.send_text(
            room_id,
            f"{title}: {TITLES[self.id]}{language}. {goal}",
            self.data("release", code=challenge["code"]),
        )

    def week(self, bot, room_id: str, now: float) -> list[dict]:
        """This week's leaderboard of the group, over all games."""
        return [
            {"name": bot.display_name(row["user_id"]), "points": row["total"], "games": row["games"]}
            for row in self.scores.leaderboard(room_id, now)
        ]

    def send_state(self, bot, room_id: str, code: str, user_id: str) -> None:
        """Someone opened the screen. Their history can be too short to have everything."""
        now = time.time()
        challenge = (
            self.scores.find_challenge(code, room_id)
            if code
            else self.scores.latest_challenge(room_id, self.id)
        )
        fields: dict = {"user": user_id, "week": self.week(bot, room_id, now)}
        is_running = challenge and challenge["started_at"] > now - CHALLENGE_SECONDS
        if is_running and challenge["game"] == self.id:
            is_battle = self.scores.battle_of_challenge(challenge["id"]) is not None
            fields["round"] = {**self.round_data(challenge), "battle": is_battle}
            fields["best"] = [
                {"user": row["user_id"], "name": bot.display_name(row["user_id"]),
                 "points": row["best"]}
                for row in self.scores.round_scores(challenge["id"])
            ]  # fmt: skip
            fields["tries"] = self.scores.attempts(challenge["id"], user_id)
            began = self.scores.began_at(challenge["id"], user_id)
            fields["began"] = began is not None
        bot.send_activity(room_id, self.data("state", **fields))

    def open_shared(self, bot, room_id: str, code: str, user_id: str) -> None:
        """Someone used the button of a round that was shared from another group."""
        if self.scores.find_challenge(code, room_id):
            return  # opened by someone else a moment ago
        if self.scores.find_battle(code):
            self.join_battle(bot, room_id, code, user_id, announce=False)
            return
        shared = self.scores.find_challenge(code)
        if not shared or shared["game"] != self.id:
            self.notify(bot, room_id, user_id, "not-available")
            return
        challenge = self.scores.start_challenge(
            room_id, code, self.id, shared["text"], shared["language"], time.time()
        )
        self.show_challenge(bot, room_id, challenge, shared=True)
        self.after_start(bot, room_id, challenge)

    def join_battle(self, bot, room_id: str, code: str, user_id: str, announce: bool = True) -> None:
        battle = self.scores.find_battle(code)
        if not battle:
            self.notify(bot, room_id, user_id, "unknown-code")
        elif battle["game"] != self.id:
            self.notify(bot, room_id, user_id, "other-game", game=TITLES[battle["game"]])
        elif battle["started_at"] <= time.time() - CHALLENGE_SECONDS:
            self.notify(bot, room_id, user_id, "battle-over")
        elif self.scores.find_challenge(code, room_id):
            self.notify(bot, room_id, user_id, "already-in")
        elif len(groups := self.scores.battle_groups(battle["id"])) >= MAX_BATTLE_GROUPS:
            self.notify(bot, room_id, user_id, "battle-full", groups=MAX_BATTLE_GROUPS)
        else:
            name = self.enter_battle(bot, room_id, battle, announce)
            for group in groups:
                self.in_group(group, self.notify, bot, group["room_id"], None, "joined", group=name)

    def enter_battle(self, bot, room_id: str, battle, announce: bool = True) -> str:
        """Returns the group's name."""
        name, members = bot.group_info(room_id)
        challenge = self.scores.join_battle(battle, room_id, name, members)
        self.show_challenge(bot, room_id, challenge, battle=True, shared=not announce)
        if announce:
            self.release(bot, room_id, challenge, is_battle=True)
        self.after_start(bot, room_id, challenge)
        self.changed_battles.add(battle["id"])
        return name

    def standings(self, battle, room_id: str, final: bool = False) -> dict:
        """The battle's scoreboard for one group's screens."""
        groups = [
            {**dict(group), "best": self.scores.best_scores(group["challenge_id"])}
            for group in self.scores.battle_groups(battle["id"])
        ]
        rows, counted = rank_groups(groups)
        # Room IDs stay private: each group only learns which row is its own
        return self.data(
            "standings",
            code=battle["code"],
            counted=counted,
            final=final,
            groups=[
                {**{k: v for k, v in row.items() if k != "room_id"}, "mine": row["room_id"] == room_id}
                for row in rows
            ],
        )

    def in_group(self, room, action, *args, **values) -> None:
        """Runs an action for one group. A group that removed the bot must not affect the others."""
        try:
            action(*args, **values)
        except httpx.HTTPStatusError as error:
            log.warning("Could not reach %s: %s", room["room_id"], error)

    def on_tick(self, bot) -> None:
        """Updates changed scoreboards together, and shows the results of ended battles."""
        ended = {b["id"]: b for b in self.scores.ended_battles(self.id, time.time() - CHALLENGE_SECONDS)}
        changed, self.changed_battles = self.changed_battles | ended.keys(), set()
        for battle_id in changed:
            final = battle_id in ended
            if final:
                self.scores.finish_battle(battle_id)
            for group in self.scores.battle_groups(battle_id):
                battle = self.scores.battle_of_challenge(group["challenge_id"])
                board = self.standings(battle, group["room_id"], final)
                self.in_group(group, bot.send_activity, group["room_id"], board)

    def begin(self, bot, room_id: str, event: dict, code: str) -> None:
        """Someone pressed Start. Only games with a clock need this."""

    def score_attempt(self, bot, room_id: str, event: dict, code: str) -> None:
        now = time.time()
        event_id, user_id = event["event_id"], event["sender"]
        challenge = self.scores.find_challenge(code, room_id)
        if not challenge or challenge["game"] != self.id or self.scores.is_scored(event_id):
            return
        sent_at = event.get("origin_server_ts", 0) / 1000
        if sent_at > challenge["started_at"] + CHALLENGE_SECONDS:
            self.notify(bot, room_id, user_id, "over")
            return
        battle = self.scores.battle_of_challenge(challenge["id"])
        if battle and self.scores.plays_for_other_group(battle["id"], challenge["id"], user_id):
            self.notify(bot, room_id, user_id, "other-group")
            return
        if self.scores.attempts(challenge["id"], user_id) >= self.max_tries:
            self.notify(bot, room_id, user_id, "no-tries")
            return
        try:
            result = self.judge(bot, challenge, event)
        except Refused as refused:
            self.notify(bot, room_id, user_id, refused.key)
            return
        except Exception:
            log.exception("Could not score %s", event_id)
            self.notify(bot, room_id, user_id, "cannot-check")
            return
        self.scores.add_score(event_id, challenge, user_id, result.points, now)
        bot.send_activity(
            room_id,
            self.data(
                "score",
                code=code,
                user=user_id,
                name=bot.display_name(user_id),
                points=result.points,
                comment=say(result.comment),
                tries=self.scores.attempts(challenge["id"], user_id),
                week=self.week(bot, room_id, now),
                **result.details,
            ),
        )
        if battle:
            self.scores.update_battle_group(battle["id"], room_id, *bot.group_info(room_id))
            self.changed_battles.add(battle["id"])
