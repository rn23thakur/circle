"""A made-up family's chat, for the demo (seed_demo.py).

Five weeks in which everyone talks, then Dadi goes quiet. The same every time, so the
demo can be rehearsed.
"""

import random
from dataclasses import dataclass
from datetime import datetime, timedelta

from scores import IST

GROUP = "Sharma Parivaar"
NAMES = {"dadi": "Dadi", "meera": "Meera", "kabir": "Kabir", "ravi": "Ravi"}

WEEKS = 5
QUIET_DAYS = 6  # how long ago Dadi stopped
TRIP = ("Goa trip", "Train at 6 in the morning. Bring snacks.", 9)  # days from now

# (who starts, what they say, who answers with what)
THREADS = [
    ("dadi", "Did everyone eat?", [("meera", "Yes Dadi, just finished."), ("kabir", "Eating now!")]),
    ("dadi", "The tulsi plant has new leaves.", [("meera", "It looks so healthy now.")]),
    ("dadi", "I found your grandfather's old radio.", [("kabir", "Does it still work?")]),
    ("dadi", "My knee is much better today.", [("meera", "So happy to hear that.")]),
    ("dadi", "I am making gajar halwa on Sunday.", [("ravi", "Count me in."), ("kabir", "Save some for me!")]),
    ("meera", "Made dal the way Dadi taught me.", [("dadi", "Did you add the hing?")]),
    ("meera", "Who is picking up the parcel?", [("ravi", "I will, on the way home.")]),
    ("meera", "Sunday lunch at our place?", [("dadi", "I will bring the pickle."), ("ravi", "Sounds good.")]),
    ("kabir", "Got the internship interview!", [("dadi", "Very proud of you beta."), ("meera", "Amazing news!")]),
    ("kabir", "Exams are eating me alive.", [("dadi", "Sleep well and eat on time.")]),
    ("kabir", "Match tonight, don't call me.", [("ravi", "Who do you think wins?")]),
    ("ravi", "Look at the sunset from the office.", [("meera", "Lovely colours.")]),
    ("ravi", "The electricity bill is paid.", [("meera", "Thank you!")]),
    ("ravi", "Traffic is terrible today.", [("dadi", "Drive slowly.")]),
]  # fmt: skip

# What Dadi said last, for the others to pick up
LAST_WORDS = "The mango pickle is ready. Who wants a jar?"


@dataclass(frozen=True)
class Line:
    key: int
    user: str
    at: datetime
    text: str = ""
    reply_to: int | None = None
    reaction_to: int | None = None


def timeline(now: datetime, seed: int = 165) -> list[Line]:
    chance = random.Random(seed)
    today = now.astimezone(IST).replace(hour=0, minute=0, second=0, microsecond=0)
    lines: list[Line] = []

    def add(user, at, **what) -> int:
        lines.append(Line(len(lines), user, at, **what))
        return len(lines) - 1

    threads: list = []
    for ago in range(WEEKS * 7, 0, -1):
        day = today - timedelta(days=ago)
        here = {user for user in NAMES if user != "dadi" or ago > QUIET_DAYS}
        hour = 9
        for _ in range(3):
            if not threads:
                threads = chance.sample(THREADS, len(THREADS))
            starter, text, answers = threads.pop()
            if starter not in here:
                continue
            at = day + timedelta(hours=hour, minutes=chance.randint(0, 59))
            first = add(starter, at, text=text)
            for user, answer in answers:
                if user not in here:
                    continue
                at += timedelta(minutes=chance.randint(2, 9))
                add(user, at, text=answer, reply_to=first)
            if chance.random() < 0.5:
                others = sorted(here - {starter})
                add(chance.choice(others), at + timedelta(minutes=3), reaction_to=first)
            hour += 4
        if ago == QUIET_DAYS + 1:
            add("dadi", day + timedelta(hours=21), text=LAST_WORDS)
    return lines
