"""Lets people find each other by phone number.

The app (fluffychat/lib/circle/phone/) sends the user's own number once, and later the full
number of someone they look for. Nobody can see a list of numbers, or which number someone has.

Numbers are NOT verified: anyone can enter any number that nobody else has. The app says so
next to search results. To give a number back to its owner, see README.md.
"""

import json
import os
import sqlite3
import sys
import threading
import time
import unicodedata

from service import SignIn, make_handler, serve

PORT = 8094
PATH = "/phone"
MAX_BYTES = 4 * 1024
MAX_NAME = 200

# Against trying out many numbers. Counts looking up and entering numbers.
LIMITS = ((60 * 60, 30), (24 * 60 * 60, 100))  # (seconds, at most)

SCHEMA = """
CREATE TABLE IF NOT EXISTS phones (
  user_id TEXT PRIMARY KEY,
  number TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  avatar TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS lookups (user_id TEXT NOT NULL, at REAL NOT NULL);
CREATE INDEX IF NOT EXISTS lookups_user ON lookups (user_id, at);
"""


def normalize(text) -> str | None:
    """'098765 43210' becomes '+919876543210'. None if it can't be a phone number."""
    if not isinstance(text, str) or len(text) > 40:
        return None
    digits, plus = "", False
    for letter in text.strip():
        if letter.isdecimal():
            digits += str(unicodedata.decimal(letter))  # also Devanagari and other digits
        elif letter == "+" and not digits and not plus:
            plus = True
        elif not letter.isspace() and letter not in "-().\u2010\u2011\u2013\u202a\u202c":
            return None  # the last two are invisible marks in numbers copied from phones
    if not plus and digits.startswith("00"):
        plus, digits = True, digits[2:]
    if not plus:  # Indian numbers without the country code
        if len(digits) == 11 and digits[0] == "0":
            digits = digits[1:]
        if len(digits) == 10:
            digits = "91" + digits
    if digits.startswith("91"):
        return f"+{digits}" if len(digits) == 12 and digits[2] in "6789" else None
    return f"+{digits}" if plus and 8 <= len(digits) <= 15 and digits[0] != "0" else None


class Phones:
    def __init__(self, path: str):
        self.lock = threading.Lock()
        self.db = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)

    def answer(self, data: bytes, user: str) -> dict:
        """`{"error": reason}` if it isn't possible: invalid, taken or slow-down."""
        request = json.loads(data)
        work = {"mine": self.mine, "set": self.set, "remove": self.remove, "find": self.find}
        with self.lock:
            return work[request["do"]](user, request)

    def mine(self, user: str, request: dict) -> dict:
        """The user's own number. Also keeps their name and picture up to date."""
        row = self.db.execute("SELECT number FROM phones WHERE user_id = ?", (user,)).fetchone()
        if row:
            self.db.execute(
                "UPDATE phones SET name = ?, avatar = ? WHERE user_id = ?",
                (*self.profile(request), user),
            )
        return {"number": row["number"] if row else None}

    def set(self, user: str, request: dict) -> dict:
        number = normalize(request.get("number"))
        if not number:
            return {"error": "invalid"}
        if self.is_too_fast(user):
            return {"error": "slow-down"}
        owner = self.owner(number)
        if owner and owner["user_id"] != user:
            return {"error": "taken"}
        self.db.execute(
            "INSERT OR REPLACE INTO phones (user_id, number, name, avatar) VALUES (?, ?, ?, ?)",
            (user, number, *self.profile(request)),
        )
        return {"number": number}

    def remove(self, user: str, _request: dict) -> dict:
        self.db.execute("DELETE FROM phones WHERE user_id = ?", (user,))
        return {"number": None}

    def find(self, user: str, request: dict) -> dict:
        number = normalize(request.get("number"))
        if not number:
            return {"person": None}  # still typing
        if self.is_too_fast(user):
            return {"error": "slow-down"}
        row = self.owner(number)
        if not row:
            return {"person": None}
        person = {"user_id": row["user_id"], "display_name": row["name"] or None}
        return {"person": {**person, "avatar_url": row["avatar"] or None}}

    def owner(self, number: str) -> sqlite3.Row | None:
        return self.db.execute("SELECT * FROM phones WHERE number = ?", (number,)).fetchone()

    @staticmethod
    def profile(request: dict) -> tuple[str, str]:
        name, avatar = request.get("name"), request.get("avatar")
        is_picture = isinstance(avatar, str) and avatar.startswith("mxc://") and len(avatar) < 300
        return (name[:MAX_NAME] if isinstance(name, str) else "", avatar if is_picture else "")

    def is_too_fast(self, user: str) -> bool:
        now = time.time()
        self.db.execute("DELETE FROM lookups WHERE at < ?", (now - LIMITS[-1][0],))
        for seconds, most in LIMITS:
            count = self.db.execute(
                "SELECT count(*) FROM lookups WHERE user_id = ? AND at > ?", (user, now - seconds)
            ).fetchone()[0]
            if count >= most:
                return True
        self.db.execute("INSERT INTO lookups VALUES (?, ?)", (user, now))
        return False


def main() -> None:
    path = os.environ.get("PHONES_PATH", "/data/phones.db")
    if sys.argv[1:2] == ["remove"] and len(sys.argv) == 3:  # when someone took another's number
        number = normalize(sys.argv[2])
        with sqlite3.connect(path) as db:
            count = db.execute("DELETE FROM phones WHERE number = ?", (number,)).rowcount
        print("Removed" if count else "Nobody has this number")
        return
    sign_in = SignIn(os.environ.get("HOMESERVER_URL", "http://synapse:8008"))
    work = Phones(path).answer
    serve(PORT, make_handler(PATH, {"application/json"}, MAX_BYTES, sign_in, work, personal=True))


if __name__ == "__main__":
    main()
