"""Circle backend: the bot that runs challenges, reminds people of events and nudges them."""

import logging
import os
import sys
import time
from functools import partial

import httpx

from challenges.name_it import NameIt
from challenges.quick_quiz import QuickQuiz
from challenges.tongue_twister import TongueTwister
from events import Events
from matrix_bot import MatrixBot
from nudges import Nudges, on_state
from sarvam import Sarvam
from scores import Scores

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
logging.getLogger("httpx").setLevel(logging.WARNING)
log = logging.getLogger("circle")


def main() -> None:
    missing = [k for k in ("SARVAM_API_KEY", "CIRCLE_BOT_PASSWORD") if not os.environ.get(k)]
    if missing:
        # Exit normally so teammates without a key can still run the rest of the app
        log.warning("Not starting. Add these to .env: %s", ", ".join(missing))
        sys.exit(0)

    scores = Scores(os.environ.get("DATABASE_PATH", "/data/circle.db"))
    bot = MatrixBot(
        os.environ.get("HOMESERVER_URL", "http://synapse:8008"),
        os.environ.get("CIRCLE_BOT_USER", "circle-bot"),
        os.environ["CIRCLE_BOT_PASSWORD"],
        scores,
    )
    sarvam = Sarvam()
    games = [game(sarvam, scores) for game in (TongueTwister, NameIt, QuickQuiz)]
    events = Events(scores, sarvam.chat)
    nudges = Nudges(scores, events, partial(sarvam.chat, temperature=0.4))

    def on_activity(bot, room_id: str, event: dict) -> None:
        for game in games:  # each one only takes its own
            game.on_activity(bot, room_id, event)

    def on_tick(bot) -> None:
        for game in games:
            game.on_tick(bot)
        events.on_tick(bot)
        nudges.on_tick(bot)

    while True:
        try:
            bot.login()
            break
        except httpx.HTTPStatusError as error:
            if error.response.status_code == 403:
                log.error("Bot login refused. Run ./scripts/setup-bot.sh")
                sys.exit(0)
            log.warning("Synapse error, retrying: %s", error)
        except httpx.HTTPError as error:
            log.warning("Waiting for Synapse: %s", error)
        time.sleep(3)
    bot.run(on_activity, on_state(events, nudges), on_tick)


if __name__ == "__main__":
    main()
