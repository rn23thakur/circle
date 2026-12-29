"""Saves challenges, scores, events and the bot's place in the chat history (SQLite)."""

import json
import sqlite3
from datetime import datetime, timedelta, timezone

IST = timezone(timedelta(hours=5, minutes=30))

SCHEMA = """
CREATE TABLE IF NOT EXISTS challenges (
    id INTEGER PRIMARY KEY, room_id TEXT, text TEXT, language TEXT,
    started_at REAL, code TEXT, game TEXT DEFAULT 'tongue-twister'
);
CREATE TABLE IF NOT EXISTS scores (
    event_id TEXT PRIMARY KEY, challenge_id INTEGER, room_id TEXT,
    user_id TEXT, score INTEGER, created_at REAL
);
CREATE TABLE IF NOT EXISTS begins (
    challenge_id INTEGER, user_id TEXT, began_at REAL, PRIMARY KEY (challenge_id, user_id)
);
CREATE TABLE IF NOT EXISTS battles (
    id INTEGER PRIMARY KEY, code TEXT UNIQUE, text TEXT, language TEXT,
    started_at REAL, finished INTEGER DEFAULT 0, game TEXT DEFAULT 'tongue-twister'
);
CREATE TABLE IF NOT EXISTS battle_groups (
    battle_id INTEGER, room_id TEXT, challenge_id INTEGER, name TEXT,
    members INTEGER, PRIMARY KEY (battle_id, room_id)
);
CREATE TABLE IF NOT EXISTS events (id TEXT PRIMARY KEY, data TEXT);
CREATE TABLE IF NOT EXISTS changes (matrix_event_id TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS chats (user_id TEXT PRIMARY KEY, room_id TEXT);
CREATE TABLE IF NOT EXISTS announced (
    event_id TEXT, target TEXT, day TEXT, PRIMARY KEY (event_id, target, day)
);
CREATE TABLE IF NOT EXISTS optins (user_id TEXT PRIMARY KEY, language TEXT);
CREATE TABLE IF NOT EXISTS nudged (user_id TEXT PRIMARY KEY, at REAL);
CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT);
"""


def week_start(now: float) -> float:
    """Monday 00:00 India time, as a timestamp."""
    day = datetime.fromtimestamp(now, IST).replace(hour=0, minute=0, second=0, microsecond=0)
    return (day - timedelta(days=day.weekday())).timestamp()


class Scores:
    def __init__(self, path: str):
        self.db = sqlite3.connect(path, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)
        # Databases from before challenges could be shared, and from before there were several
        self.add_column("challenges", "code", "TEXT")
        for table in ("challenges", "battles"):
            self.add_column(table, "game", "TEXT DEFAULT 'tongue-twister'")

    def add_column(self, table: str, name: str, kind: str) -> None:
        if name not in [row["name"] for row in self.db.execute(f"PRAGMA table_info({table})")]:
            self.db.execute(f"ALTER TABLE {table} ADD COLUMN {name} {kind}")

    def get_setting(self, key: str) -> str | None:
        row = self.db.execute("SELECT value FROM settings WHERE key = ?", (key,)).fetchone()
        return row["value"] if row else None

    def set_setting(self, key: str, value: str) -> None:
        self.db.execute("INSERT OR REPLACE INTO settings VALUES (?, ?)", (key, value))

    # Events, see events.py

    def find_event(self, event_id: str) -> dict | None:
        row = self.db.execute("SELECT data FROM events WHERE id = ?", (event_id,)).fetchone()
        return json.loads(row["data"]) if row else None

    def all_events(self) -> list[tuple[str, dict]]:
        rows = self.db.execute("SELECT id, data FROM events ORDER BY rowid").fetchall()
        return [(row["id"], json.loads(row["data"])) for row in rows]

    def save_event(self, event_id: str, event: dict) -> None:
        self.db.execute(
            "INSERT INTO events VALUES (?, ?) ON CONFLICT (id) DO UPDATE SET data = excluded.data",
            (event_id, json.dumps(event)),
        )

    def delete_event(self, event_id: str) -> None:
        self.db.execute("DELETE FROM events WHERE id = ?", (event_id,))

    def is_handled(self, matrix_event_id: str) -> bool:
        return bool(
            self.db.execute(
                "SELECT 1 FROM changes WHERE matrix_event_id = ?", (matrix_event_id,)
            ).fetchone()
        )

    def set_handled(self, matrix_event_id: str) -> None:
        self.db.execute("INSERT OR IGNORE INTO changes VALUES (?)", (matrix_event_id,))

    def find_chat(self, user_id: str) -> str | None:
        """The person's private chat with the bot."""
        row = self.db.execute("SELECT room_id FROM chats WHERE user_id = ?", (user_id,)).fetchone()
        return row["room_id"] if row else None

    def set_chat(self, user_id: str, room_id: str) -> None:
        self.db.execute("INSERT OR REPLACE INTO chats VALUES (?, ?)", (user_id, room_id))

    def is_announced(self, event_id: str, target: str, day: str) -> bool:
        return bool(
            self.db.execute(
                "SELECT 1 FROM announced WHERE event_id = ? AND target = ? AND day = ?",
                (event_id, target, day),
            ).fetchone()
        )

    def set_announced(self, event_id: str, target: str, day: str) -> None:
        self.db.execute("INSERT OR IGNORE INTO announced VALUES (?, ?, ?)", (event_id, target, day))

    # Nudges, see nudges.py

    def set_optin(self, user_id: str, enabled: bool, language: str) -> None:
        if enabled:
            self.db.execute("INSERT OR REPLACE INTO optins VALUES (?, ?)", (user_id, language))
        else:
            self.db.execute("DELETE FROM optins WHERE user_id = ?", (user_id,))

    def optins(self) -> dict[str, str]:
        """Who wants nudges, and in which language."""
        rows = self.db.execute("SELECT user_id, language FROM optins")
        return {row["user_id"]: row["language"] for row in rows}

    def set_nudged(self, user_id: str, at: datetime) -> None:
        self.db.execute("INSERT OR REPLACE INTO nudged VALUES (?, ?)", (user_id, at.timestamp()))

    def clear_nudged(self, user_ids: list[str]) -> None:
        self.db.executemany("DELETE FROM nudged WHERE user_id = ?", [(u,) for u in user_ids])

    def last_nudges(self) -> dict[str, datetime]:
        rows = self.db.execute("SELECT user_id, at FROM nudged")
        return {row["user_id"]: datetime.fromtimestamp(row["at"], IST) for row in rows}

    # Challenges

    def start_challenge(
        self, room_id: str, code: str, game: str, text: str, language: str, now: float
    ) -> sqlite3.Row:
        """`code` names the round. Groups it is shared with use the same code."""
        self.db.execute(
            "INSERT INTO challenges (room_id, code, game, text, language, started_at) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (room_id, code, game, text, language, now),
        )
        return self.find_challenge(code, room_id)

    def find_challenge(self, code: str, room_id: str | None = None) -> sqlite3.Row | None:
        """The challenge with this code in one group, or the first one in any group."""
        return self.db.execute(
            "SELECT * FROM challenges WHERE code = ? AND room_id = COALESCE(?, room_id) ORDER BY id",
            (code, room_id),
        ).fetchone()

    def latest_challenge(self, room_id: str, game: str) -> sqlite3.Row | None:
        return self.db.execute(
            "SELECT * FROM challenges WHERE room_id = ? AND game = ? ORDER BY id DESC LIMIT 1",
            (room_id, game),
        ).fetchone()

    def recent_texts(self, room_id: str, game: str) -> list[str]:
        rows = self.db.execute(
            "SELECT text FROM challenges WHERE room_id = ? AND game = ? ORDER BY id DESC LIMIT 4",
            (room_id, game),
        )
        return [row["text"] for row in rows]

    def is_scored(self, event_id: str) -> bool:
        return bool(
            self.db.execute("SELECT 1 FROM scores WHERE event_id = ?", (event_id,)).fetchone()
        )

    def attempts(self, challenge_id: int, user_id: str) -> int:
        return self.db.execute(
            "SELECT COUNT(*) FROM scores WHERE challenge_id = ? AND user_id = ?",
            (challenge_id, user_id),
        ).fetchone()[0]

    def add_score(self, event_id, challenge, user_id: str, score: int, now: float) -> None:
        self.db.execute(
            "INSERT OR IGNORE INTO scores VALUES (?, ?, ?, ?, ?, ?)",
            (event_id, challenge["id"], challenge["room_id"], user_id, score, now),
        )

    def round_scores(self, challenge_id: int) -> list[sqlite3.Row]:
        """Each player's best score in one round, highest first."""
        return self.db.execute(
            "SELECT user_id, MAX(score) AS best FROM scores WHERE challenge_id = ? "
            "GROUP BY user_id ORDER BY best DESC",
            (challenge_id,),
        ).fetchall()

    def set_began(self, challenge_id: int, user_id: str, at: float) -> None:
        """Only the first time counts."""
        self.db.execute(
            "INSERT OR IGNORE INTO begins VALUES (?, ?, ?)", (challenge_id, user_id, at)
        )

    def began_at(self, challenge_id: int, user_id: str) -> float | None:
        row = self.db.execute(
            "SELECT began_at FROM begins WHERE challenge_id = ? AND user_id = ?",
            (challenge_id, user_id),
        ).fetchone()
        return row["began_at"] if row else None

    def leaderboard(self, room_id: str, now: float) -> list[sqlite3.Row]:
        """This week in this group: each member's best score of every game, added up."""
        return self.db.execute(
            "SELECT user_id, SUM(best) AS total, COUNT(*) AS games FROM ("
            "  SELECT user_id, game, MAX(score) AS best FROM scores"
            "  JOIN challenges ON challenges.id = challenge_id"
            "  WHERE scores.room_id = ? AND created_at >= ? GROUP BY user_id, game"
            ") GROUP BY user_id ORDER BY total DESC, user_id LIMIT 10",
            (room_id, week_start(now)),
        ).fetchall()

    # Battles: several groups playing the same round

    def create_battle(
        self, code: str, game: str, text: str, language: str, now: float
    ) -> sqlite3.Row:
        self.db.execute(
            "INSERT INTO battles (code, game, text, language, started_at) VALUES (?, ?, ?, ?, ?)",
            (code, game, text, language, now),
        )
        return self.find_battle(code)

    def find_battle(self, code: str) -> sqlite3.Row | None:
        return self.db.execute("SELECT * FROM battles WHERE code = ?", (code,)).fetchone()

    def join_battle(self, battle: sqlite3.Row, room_id: str, name: str, members: int) -> sqlite3.Row:
        challenge = self.start_challenge(
            room_id, battle["code"], battle["game"], battle["text"], battle["language"],
            battle["started_at"],
        )
        self.db.execute(
            "INSERT INTO battle_groups (battle_id, room_id, challenge_id, name, members) "
            "VALUES (?, ?, ?, ?, ?)",
            (battle["id"], room_id, challenge["id"], name, members),
        )
        return challenge

    def update_battle_group(self, battle_id: int, room_id: str, name: str, members: int) -> None:
        self.db.execute(
            "UPDATE battle_groups SET name = ?, members = ? WHERE battle_id = ? AND room_id = ?",
            (name, members, battle_id, room_id),
        )

    def battle_groups(self, battle_id: int) -> list[sqlite3.Row]:
        return self.db.execute(
            "SELECT * FROM battle_groups WHERE battle_id = ? ORDER BY challenge_id", (battle_id,)
        ).fetchall()

    def battle_of_challenge(self, challenge_id: int) -> sqlite3.Row | None:
        return self.db.execute(
            "SELECT battles.* FROM battles JOIN battle_groups ON battle_id = battles.id "
            "WHERE challenge_id = ?",
            (challenge_id,),
        ).fetchone()

    def ended_battles(self, game: str, started_before: float) -> list[sqlite3.Row]:
        """Battles that are over, but whose result was not posted yet."""
        return self.db.execute(
            "SELECT * FROM battles WHERE finished = 0 AND game = ? AND started_at <= ?",
            (game, started_before),
        ).fetchall()

    def finish_battle(self, battle_id: int) -> None:
        self.db.execute("UPDATE battles SET finished = 1 WHERE id = ?", (battle_id,))

    def plays_for_other_group(self, battle_id: int, challenge_id: int, user_id: str) -> bool:
        return bool(
            self.db.execute(
                "SELECT 1 FROM scores JOIN battle_groups USING (challenge_id) "
                "WHERE battle_id = ? AND challenge_id != ? AND user_id = ?",
                (battle_id, challenge_id, user_id),
            ).fetchone()
        )

    def best_scores(self, challenge_id: int) -> list[int]:
        """Each player's best score, highest first."""
        return [row["best"] for row in self.round_scores(challenge_id)]
