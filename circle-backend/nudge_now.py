"""Scores all groups and sends the nudges that are due right away, for trying it out.

docker compose exec circle-backend python nudge_now.py
docker compose exec circle-backend python nudge_now.py --test @you:circle.local
"""

import logging
import os
import sys
from functools import partial

from engagement import Nudge
from events import Events
from matrix_bot import MatrixBot
from nudges import Nudges
from sarvam import Sarvam
from scores import Scores


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(name)s %(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)
    store = Scores(os.environ.get("DATABASE_PATH", "/data/circle.db"))
    bot = MatrixBot(
        os.environ.get("HOMESERVER_URL", "http://synapse:8008"),
        os.environ.get("CIRCLE_BOT_USER", "circle-bot"),
        os.environ["CIRCLE_BOT_PASSWORD"],
        store,
    )
    bot.login("CIRCLENOW")  # its own device, so the running bot stays signed in
    sarvam = Sarvam()
    nudges = Nudges(store, Events(store, sarvam.chat), partial(sarvam.chat, temperature=0.4))
    if sys.argv[1:2] == ["--test"] and len(sys.argv) == 3:
        # One message, to check that notifications arrive
        text = "This is a test nudge from Circle."
        nudges.send(bot, Nudge(sys.argv[2], "quiet"), "", text, nudges.now())
    else:
        print(f"Sent {nudges.run(bot)} nudges")


if __name__ == "__main__":
    main()
