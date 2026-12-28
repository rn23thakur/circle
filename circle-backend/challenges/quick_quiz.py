"""Quick Quiz: five questions, the same for everyone, each player in their own language.

The questions are in quiz.json, in all languages. scripts/make-languages.sh writes that file
before the app is deployed, see tools/make_languages.py.
"""

import json
import logging
import random
from pathlib import Path

from challenges.game import LANGUAGES, Game, Refused, Result

log = logging.getLogger("quick_quiz")

QUESTIONS = 5
POINTS_EACH = 15
MAX_BONUS = 25  # for quick answers
FAST, SLOW = 20, 90  # seconds for the full bonus, and for none

BANK_FILE = Path(__file__).with_name("quiz.json")


def load_bank(path: Path = BANK_FILE) -> dict[str, dict]:
    """{id: {"answer": 0-3, "texts": {language: [question, option, option, option, option]}}}"""
    if not path.exists():
        return {}
    bank = json.loads(path.read_text("utf-8"))
    return {key: item for key, item in bank.items() if item["texts"].keys() >= LANGUAGES.keys()}


def score(right: int, seconds: float | None) -> int:
    """The bonus needs right answers too, so guessing quickly doesn't pay."""
    speed = 0.0
    if seconds is not None:
        speed = min(1.0, max(0.0, (SLOW - seconds) / (SLOW - FAST)))
    return right * POINTS_EACH + round(MAX_BONUS * speed * right / QUESTIONS)


class QuickQuiz(Game):
    id = "quick-quiz"
    goal = "Five questions. Who is quickest?"
    max_tries = 1

    def __init__(self, sarvam, scores, bank: dict | None = None):
        super().__init__(sarvam, scores)
        self.bank = load_bank() if bank is None else bank
        if len(self.bank) < QUESTIONS:
            log.warning("No questions for Quick Quiz. Run ./scripts/make-languages.sh")

    def create(self, language: str, recent: list[str]) -> tuple[str, str]:
        if len(self.bank) < QUESTIONS:
            raise Refused("not-ready")
        used = {key for text in recent for key in json.loads(text)}
        fresh = [key for key in self.bank if key not in used]
        choices = fresh if len(fresh) >= QUESTIONS else list(self.bank)
        return json.dumps(random.sample(choices, QUESTIONS)), ""

    def public(self, text: str) -> dict:
        return {"questions": QUESTIONS}  # the questions themselves come after Start

    def begin(self, bot, room_id: str, event: dict, code: str) -> None:
        """Sends the questions in the player's language. From now on the clock runs."""
        user_id = event["sender"]
        language = event["content"]["circle.challenge"].get("language")
        challenge = self.scores.find_challenge(code, room_id)
        if not challenge or challenge["game"] != self.id or language not in LANGUAGES:
            return
        keys = json.loads(challenge["text"])
        if not all(key in self.bank for key in keys):  # the questions were made anew
            self.notify(bot, room_id, user_id, "not-available")
            return
        self.scores.set_began(challenge["id"], user_id, event["origin_server_ts"] / 1000)
        texts = [self.bank[key]["texts"][language] for key in keys]
        list_ = [{"question": text[0], "options": text[1:]} for text in texts]
        bot.send_activity(room_id, self.data("questions", code=code, user=user_id, list=list_))

    def judge(self, bot, challenge, event: dict) -> Result:
        picks = event["content"]["circle.challenge"].get("picks")
        keys = json.loads(challenge["text"])
        if not (
            isinstance(picks, list)
            and len(picks) == len(keys)
            and all(type(pick) is int and 0 <= pick < 4 for pick in picks)
            and all(key in self.bank for key in keys)
        ):
            raise Refused("cannot-check")
        answers = [self.bank[key]["answer"] for key in keys]
        right = sum(pick == answer for pick, answer in zip(picks, answers))
        began = self.scores.began_at(challenge["id"], event["sender"])
        seconds = event["origin_server_ts"] / 1000 - began if began is not None else None
        points = score(right, seconds)
        words = {5: "perfect", 4: "great", 3: "good-try", 2: "good-try"}
        details = {"right": right, "answers": answers, "picks": picks}
        return Result(points, words.get(right, "keep-going"), details)
