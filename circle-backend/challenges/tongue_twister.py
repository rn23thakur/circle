"""Tongue twister challenge: the bot says a line, members repeat it as a voice note.

Everything happens on the challenge screen. The group chat only gets one message when a
new challenge is released.
"""

import logging
import random
import secrets
import time
import unicodedata
from difflib import SequenceMatcher

import httpx

log = logging.getLogger("tongue_twister")

CHALLENGE_SECONDS = 24 * 60 * 60
MAX_ATTEMPTS = 5
MAX_REQUEST_AGE = 10 * 60  # seconds. Older requests are from before the bot was here

MAX_BATTLE_GROUPS = 10
COUNTED_PLAYERS = 3  # a group's score is the average of its best players
CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"  # without 0/O and 1/I/L, which look alike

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

# Used when the AI is unavailable or writes something unusable
BACKUPS = {
    "hindi": [
        "कच्चा पापड़, पक्का पापड़",
        "चंदू के चाचा ने चंदू की चाची को चाँदनी चौक में चाँदी के चम्मच से चटनी चटाई",
        "खड़क सिंह के खड़कने से खड़कती हैं खिड़कियाँ",
        "समझ समझ के समझ को समझो, समझ समझना भी एक समझ है",
        "ऊँट ऊँचा, ऊँट की पीठ ऊँची, ऊँची पूँछ ऊँट की",
    ],
    "english": [
        "She sells seashells by the seashore",
        "Red lorry, yellow lorry, red lorry, yellow lorry",
        "Peter Piper picked a peck of pickled peppers",
    ],
}

def screen_data(kind: str, **fields) -> dict:
    """The data that challenges/tongue-twister in the app understands."""
    return {"challenge": "tongue-twister", "type": kind, **fields}


def notify(bot, room_id: str, text: str, user: str | None = None) -> None:
    """Shows a short notice on the challenge screen. With `user`, only on that person's."""
    bot.send_activity(room_id, screen_data("notice", user=user, text=text))


def normalize(text: str) -> str:
    """Keeps only what matters for sound, so spelling and punctuation don't cost points."""
    text = unicodedata.normalize("NFD", text.casefold())
    text = text.replace("\u093c", "").replace("\u0901", "\u0902")  # nukta, chandrabindu
    return "".join(c for c in text if unicodedata.category(c)[0] in "LMN")


def score(expected: str, spoken: str) -> int:
    a, b = normalize(expected), normalize(spoken)
    if not a or not b:
        return 0
    return round(100 * SequenceMatcher(None, a, b, autojunk=False).ratio())


def is_usable(text: str, language: str) -> bool:
    """Checks that the AI returned one short line in the right script."""
    _, first, last = LANGUAGES[language]
    letters = [c for c in text if unicodedata.category(c)[0] == "L"]
    return (
        "\n" not in text
        and 3 <= len(text.split()) <= 20
        and len(text) <= 160
        and bool(letters)
        and all(first <= c <= last for c in letters)
    )


def comment(points: int) -> str:
    if points >= 95:
        return "Perfect!"
    if points >= 80:
        return "Great!"
    if points >= 60:
        return "Good try!"
    return "Tongue twisted!"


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


class TongueTwister:
    def __init__(self, sarvam, scores):
        self.sarvam = sarvam
        self.scores = scores
        self.changed_battles: set[int] = set()

    def on_activity(self, bot, room_id: str, event: dict) -> None:
        content = event.get("content", {})
        data = content.get("circle.challenge")
        if not isinstance(data, dict) or data.get("challenge") != "tongue-twister":
            return
        kind, code, user_id = data.get("type"), str(data.get("code", "")), event["sender"]
        if kind == "attempt":
            self.score_voice_note(bot, room_id, event, code)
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

    def new_twister(self, language: str, recent: list[str]) -> tuple[str, str]:
        """Returns (text, language). Falls back to a saved line if the AI fails."""
        prompt = (
            f"Write one fun, family-friendly tongue twister in {language.title()}, "
            f"using only the {language.title()} script. It must be 5 to 12 words, make sense, "
            "and repeat similar sounds. No numbers. "
            "Reply with only the tongue twister on one line, without quotes or explanation."
        )
        if recent:
            prompt += " Do not repeat any of these: " + " | ".join(recent)
        try:
            text = self.sarvam.chat(prompt).strip("\"'“”‘’ ")
            if is_usable(text, language) and text not in recent:
                return text, language
            log.warning("Unusable tongue twister from AI: %r", text[:200])
        except Exception:
            log.exception("Sarvam chat failed, using a saved tongue twister")
        language = language if language in BACKUPS else "hindi"
        choices = [t for t in BACKUPS[language] if t not in recent] or BACKUPS[language]
        return random.choice(choices), language

    def start(self, bot, room_id: str, wanted: str, is_battle: bool = False) -> None:
        text, language = self.new_twister(wanted, self.scores.recent_texts(room_id))
        code = "".join(secrets.choice(CODE_LETTERS) for _ in range(6))
        if is_battle:
            battle = self.scores.create_battle(code, text, language, time.time())
            self.enter_battle(bot, room_id, battle)
        else:
            challenge = self.scores.start_challenge(room_id, code, text, language, time.time())
            self.show_challenge(bot, room_id, challenge)
            self.release(bot, room_id, challenge)
            self.send_audio(bot, room_id, challenge)
        if language != wanted:
            notify(bot, room_id, f"No {wanted.title()} one right now, so here's {language.title()}.")

    def show_challenge(self, bot, room_id: str, challenge, **fields) -> None:
        """Puts a challenge on the group's challenge screens."""
        bot.send_activity(
            room_id,
            screen_data(
                "started",
                code=challenge["code"],
                text=challenge["text"],
                language=challenge["language"],
                ends_at=round((challenge["started_at"] + CHALLENGE_SECONDS) * 1000),
                **fields,
            ),
        )

    def release(self, bot, room_id: str, challenge, is_battle: bool = False) -> None:
        """Tells the group about a new challenge. The app adds a button that opens it."""
        title = "Group battle" if is_battle else "New challenge"
        goal = "Your score counts for this group." if is_battle else "Who can say it best?"
        bot.send_text(
            room_id,
            f"{title}: Tongue Twister in {challenge['language'].title()}. {goal}",
            screen_data("release", code=challenge["code"]),
        )

    def send_audio(self, bot, room_id: str, challenge) -> None:
        try:
            audio = self.sarvam.speak(challenge["text"], LANGUAGES[challenge["language"]][0])
            url = bot.upload(audio, "tongue-twister.mp3", "audio/mpeg")
        except Exception:
            log.exception("Could not make the spoken version")
            return
        data = screen_data("audio", code=challenge["code"])
        bot.send_activity(room_id, data, url=url, info={"mimetype": "audio/mpeg"})

    def open_shared(self, bot, room_id: str, code: str, user_id: str) -> None:
        """Someone used the button of a challenge that was shared from another group."""
        if self.scores.find_challenge(code, room_id):
            return  # opened by someone else a moment ago
        if self.scores.find_battle(code):
            self.join_battle(bot, room_id, code, user_id, announce=False)
            return
        shared = self.scores.find_challenge(code)
        if not shared:
            notify(bot, room_id, "This challenge isn't available any more.", user_id)
            return
        challenge = self.scores.start_challenge(
            room_id, code, shared["text"], shared["language"], time.time()
        )
        self.show_challenge(bot, room_id, challenge, shared=True)
        self.send_audio(bot, room_id, challenge)

    def join_battle(self, bot, room_id: str, code: str, user_id: str, announce: bool = True) -> None:
        battle = self.scores.find_battle(code)
        if not battle:
            text = "I don't know that battle code. Please check it and try again."
        elif battle["started_at"] <= time.time() - CHALLENGE_SECONDS:
            text = "That battle is already over. You can start a new one."
        elif self.scores.find_challenge(code, room_id):
            text = "This group is already in that battle."
        elif len(groups := self.scores.battle_groups(battle["id"])) >= MAX_BATTLE_GROUPS:
            text = f"That battle is full ({MAX_BATTLE_GROUPS} groups)."
        else:
            name = self.enter_battle(bot, room_id, battle, announce)
            for group in groups:
                self.in_group(group, notify, bot, group["room_id"], f"{name} joined the battle!")
            return
        notify(bot, room_id, text, user_id)

    def enter_battle(self, bot, room_id: str, battle, announce: bool = True) -> str:
        """Returns the group's name."""
        name, members = bot.group_info(room_id)
        challenge = self.scores.join_battle(battle, room_id, name, members)
        self.show_challenge(bot, room_id, challenge, battle=True, shared=not announce)
        if announce:
            self.release(bot, room_id, challenge, is_battle=True)
        self.send_audio(bot, room_id, challenge)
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
        return screen_data(
            "standings",
            code=battle["code"],
            counted=counted,
            final=final,
            groups=[
                {**{k: v for k, v in row.items() if k != "room_id"}, "mine": row["room_id"] == room_id}
                for row in rows
            ],
        )

    def in_group(self, group, action, *args) -> None:
        """Runs an action for one group. A group that removed the bot must not affect the others."""
        try:
            action(*args)
        except httpx.HTTPStatusError as error:
            log.warning("Could not reach %s: %s", group["room_id"], error)

    def on_tick(self, bot) -> None:
        """Updates changed scoreboards together, and shows the results of ended battles."""
        ended = {b["id"]: b for b in self.scores.ended_battles(time.time() - CHALLENGE_SECONDS)}
        changed, self.changed_battles = self.changed_battles | ended.keys(), set()
        for battle_id in changed:
            final = battle_id in ended
            if final:
                self.scores.finish_battle(battle_id)
            for group in self.scores.battle_groups(battle_id):
                battle = self.scores.battle_of_challenge(group["challenge_id"])
                board = self.standings(battle, group["room_id"], final)
                self.in_group(group, bot.send_activity, group["room_id"], board)

    def score_voice_note(self, bot, room_id: str, event: dict, code: str) -> None:
        now = time.time()
        event_id, user_id = event["event_id"], event["sender"]
        challenge = self.scores.find_challenge(code, room_id)
        if not challenge or self.scores.is_scored(event_id):
            return
        sent_at = event.get("origin_server_ts", 0) / 1000
        if sent_at > challenge["started_at"] + CHALLENGE_SECONDS:
            notify(bot, room_id, "This challenge is over.", user_id)
            return
        battle = self.scores.battle_of_challenge(challenge["id"])
        if battle and self.scores.plays_for_other_group(battle["id"], challenge["id"], user_id):
            text = "You're already playing for another group in this battle."
            notify(bot, room_id, text, user_id)
            return
        if self.scores.attempts(challenge["id"], user_id) >= MAX_ATTEMPTS:
            notify(bot, room_id, f"You've used all {MAX_ATTEMPTS} tries for this one.", user_id)
            return
        try:
            audio = bot.download(event["content"]["url"])
            heard = self.sarvam.transcribe(audio, LANGUAGES[challenge["language"]][0])
        except Exception:
            log.exception("Could not score %s", event_id)
            notify(bot, room_id, "Sorry, I couldn't check that one. Please try again.", user_id)
            return
        if not heard:
            notify(bot, room_id, "I couldn't hear any words. Please try again.", user_id)
            return
        points = score(challenge["text"], heard)
        self.scores.add_score(event_id, challenge, user_id, points, now)
        week = [
            {"name": bot.display_name(row["user_id"]), "points": row["best"]}
            for row in self.scores.leaderboard(room_id, now)
        ]
        bot.send_activity(
            room_id,
            screen_data(
                "score",
                code=code,
                user=user_id,
                name=bot.display_name(user_id),
                points=points,
                comment=comment(points),
                heard=heard,
                week=week,
            ),
        )
        if battle:
            self.scores.update_battle_group(battle["id"], room_id, *bot.group_info(room_id))
            self.changed_battles.add(battle["id"])
