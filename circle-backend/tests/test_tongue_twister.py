"""Run from circle-backend/ with: python -m pytest"""

import sqlite3

from challenges.game import rank_groups
from challenges.tongue_twister import BACKUPS, TongueTwister, is_usable, score
from scores import Scores, week_start

GAME = "tongue-twister"


class FakeSarvam:
    def __init__(self, reply="", heard=""):
        self.reply, self.heard = reply, heard

    def chat(self, prompt, **options):
        if not self.reply:
            raise RuntimeError("API down")
        return self.reply


def test_score_ignores_spelling_and_punctuation():
    assert score("कच्चा पापड़, पक्का पापड़", "कच्चा पापड पक्का पापड।") == 100
    assert score("ऊँट ऊँचा", "ऊंट ऊंचा") == 100
    assert score("She sells seashells", "she sells sea shells!") == 100
    assert score("कच्चा पापड़, पक्का पापड़", "नमस्ते दोस्तों") < 50
    assert score("कच्चा पापड़", "") == 0


def test_backups_are_usable():
    assert all(is_usable(t, lang) for lang, texts in BACKUPS.items() for t in texts)


def test_bad_ai_text_is_rejected():
    assert not is_usable("Here is one:\nकच्चा पापड़ पक्का पापड़", "hindi")
    assert not is_usable("kachcha papad pakka papad", "hindi")


def test_falls_back_when_ai_fails():
    twister = TongueTwister(FakeSarvam(), None)
    assert twister.create("english", [])[1] == "english"
    assert twister.create("tamil", [])[1] == "hindi"


def test_leaderboard_uses_best_score_this_week(tmp_path):
    db, now = Scores(str(tmp_path / "t.db")), 1798270000.0
    current = db.start_challenge("!a", "AAA222", GAME, "x", "hindi", now)
    db.add_score("$1", current, "@r:x", 60, now)
    db.add_score("$2", current, "@r:x", 90, now)
    db.add_score("$3", current, "@p:x", 99, week_start(now) - 1)
    assert [(r["user_id"], r["total"]) for r in db.leaderboard("!a", now)] == [("@r:x", 90)]


def test_shared_challenge_is_separate_in_each_group(tmp_path):
    db, now = Scores(str(tmp_path / "t.db")), 1798270000.0
    first = db.start_challenge("!a", "AAA222", GAME, "x", "hindi", now)
    assert db.find_challenge("AAA222", "!b") is None
    assert db.find_challenge("AAA222")["id"] == first["id"]
    copy = db.start_challenge("!b", "AAA222", GAME, "x", "hindi", now + 5)
    db.add_score("$1", first, "@r:x", 60, now)
    assert (db.attempts(first["id"], "@r:x"), db.attempts(copy["id"], "@r:x")) == (1, 0)


def test_opens_a_database_from_before_sharing(tmp_path):
    path = str(tmp_path / "t.db")
    old = sqlite3.connect(path)
    old.execute("CREATE TABLE challenges (id INTEGER PRIMARY KEY, room_id TEXT, text TEXT, "
                "language TEXT, started_at REAL, active INTEGER DEFAULT 1)")  # fmt: skip
    old.execute("INSERT INTO challenges (room_id, text) VALUES ('!a', 'old')")
    old.commit()
    db = Scores(path)
    assert db.start_challenge("!a", "AAA222", GAME, "x", "hindi", 1.0)["code"] == "AAA222"
    assert db.recent_texts("!a", GAME) == ["x", "old"]


def group(name, members, *best):
    return {"name": name, "room_id": f"!{name}", "members": members, "best": list(best)}


def test_battle_counts_the_same_number_of_players():
    rows, counted = rank_groups([group("big", 20, 90, 90, 90, 80), group("small", 2, 100, 90)])
    assert counted == 2
    assert [(r["name"], r["points"], r["place"]) for r in rows] == [("small", 95, 1), ("big", 90, 2)]


def test_battle_missing_players_count_as_zero_and_ties_share_a_place():
    rows, counted = rank_groups([group("a", 5, 90), group("b", 5, 30, 30, 30), group("c", 4)])
    assert counted == 3
    assert [(r["name"], r["points"], r["place"]) for r in rows] == [("a", 30, 1), ("b", 30, 1), ("c", 0, 3)]


def test_battle_with_one_group():
    assert rank_groups([group("a", 1, 70)])[1] == 1


def test_a_person_plays_for_one_group(tmp_path):
    db, now = Scores(str(tmp_path / "t.db")), 1798270000.0
    battle = db.create_battle("ABC234", GAME, "x", "hindi", now)
    a, b = (db.join_battle(battle, room, room, 3) for room in ("!a", "!b"))
    db.add_score("$1", a, "@r:x", 80, now)
    assert db.plays_for_other_group(battle["id"], b["id"], "@r:x")
    assert not db.plays_for_other_group(battle["id"], a["id"], "@r:x")
    assert db.best_scores(a["id"]) == [80]
