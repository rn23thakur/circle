"""Tongue Twister: the bot says a line, members repeat it as a voice note."""

import logging
import random
from difflib import SequenceMatcher

from challenges.game import LANGUAGES, Game, Result, is_in_script, normalize

log = logging.getLogger("tongue_twister")

MAX_SECONDS = 29

# Used when Sarvam is unavailable or writes something unusable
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


def score(expected: str, spoken: str) -> int:
    a, b = normalize(expected), normalize(spoken)
    if not a or not b:
        return 0
    return round(100 * SequenceMatcher(None, a, b, autojunk=False).ratio())


def is_usable(text: str, language: str) -> bool:
    """Checks for one short line in the right script."""
    return (
        "\n" not in text
        and 3 <= len(text.split()) <= 20
        and len(text) <= 160
        and is_in_script(text, language)
    )


def comment(points: int) -> str:
    if points >= 95:
        return "perfect"
    if points >= 80:
        return "great"
    if points >= 60:
        return "good-try"
    return "twisted"


class TongueTwister(Game):
    id = "tongue-twister"
    goal = "Who can say it best?"
    max_tries = 5
    has_language = True

    def create(self, language: str, recent: list[str]) -> tuple[str, str]:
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

    def after_start(self, bot, room_id: str, challenge) -> None:
        try:
            audio = self.sarvam.speak(challenge["text"], LANGUAGES[challenge["language"]][0])
            url = bot.upload(audio, "tongue-twister.mp3", "audio/mpeg")
        except Exception:
            log.exception("Could not make the spoken version")
            return
        data = self.data("audio", code=challenge["code"])
        bot.send_activity(room_id, data, url=url, info={"mimetype": "audio/mpeg"})

    def judge(self, bot, challenge, event: dict) -> Result:
        heard = self.hear(bot, event, challenge["language"], MAX_SECONDS)
        points = score(challenge["text"], heard)
        return Result(points, comment(points), {"heard": heard})
