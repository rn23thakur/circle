"""The shared engine, Name It, Quick Quiz and the texts in all languages."""

import json
import time
from pathlib import Path

import pytest
from challenges import game, quick_quiz
from challenges.game import LANGUAGES, TEXTS, TITLES
from challenges.name_it import CATEGORIES, NameIt, count_items
from challenges.quick_quiz import QuickQuiz, score
from challenges.tongue_twister import TongueTwister
from scores import Scores
from tools import make_languages

REPO = Path(__file__).parents[2]
GROUP, ROHAN, PRIYA = "!g:x", "@rohan:x", "@priya:x"
BANK = {
    f"q{i}": {"answer": i % 4, "texts": {name: [f"{name} {i}?", "a", "b", "c", "d"] for name in LANGUAGES}}
    for i in range(8)
}


class FakeBot:
    def __init__(self):
        self.activity, self.texts = [], []

    def send_activity(self, room_id, data):
        self.activity.append((room_id, data))

    def send_text(self, room_id, text, data):
        self.texts.append((room_id, text, data))

    def display_name(self, user_id):
        return user_id[1:].split(":")[0].title()

    def group_info(self, room_id):
        return room_id, 4

    def download(self, url):
        return b"audio"

    def last(self, kind, room_id=None):
        return next(d for r, d in reversed(self.activity) if d["type"] == kind and room_id in (None, r))


class FakeSarvam:
    def __init__(self, heard="", reply=""):
        self.heard, self.reply, self.prompts = heard, reply, []

    def transcribe(self, audio, code, seconds):
        self.code = code
        return self.heard

    def chat(self, prompt, **options):
        self.prompts.append(prompt)
        return self.reply


count = 0


def act(what, bot, user, kind, room_id=GROUP, seconds_ago=0.0, **data):
    global count
    count += 1
    content = {"url": "mxc://x/y", "circle.challenge": {"challenge": what.id, "type": kind, **data}}
    sent = (time.time() - seconds_ago) * 1000
    event = {"event_id": f"${count}", "sender": user, "origin_server_ts": sent, "content": content}
    what.on_activity(bot, room_id, event)


@pytest.fixture
def scores(tmp_path):
    return Scores(str(tmp_path / "t.db"))


# Name It


def test_only_things_that_were_said_count():
    heard = "चम्मच थाली और थाली तवा प्रेशर कुकर umm"
    reply = "1. चम्मच\n- थाली\nथाली\nप्रेशर कुकर\nकढ़ाई\nतवा।"
    assert count_items(reply, heard) == ["चम्मच", "थाली", "प्रेशर कुकर", "तवा"]
    assert count_items("-", heard) == []


def test_categories_are_complete():
    assert len(CATEGORIES) >= 20
    for names in CATEGORIES.values():
        assert names.keys() == LANGUAGES.keys()
        assert all(game.is_in_script(name, language) for language, name in names.items())


def test_name_it_from_start_to_score(scores):
    bot, sarvam = FakeBot(), FakeSarvam("spoon plate cup spoon", "spoon\nplate\ncup\nknife")
    play = NameIt(sarvam, scores)
    act(play, bot, ROHAN, "start", language="english")
    round_ = bot.last("started")
    assert round_["names"].keys() == LANGUAGES.keys()
    assert bot.texts[0][1].startswith("New challenge: Name It.")
    for _ in range(4):
        act(play, bot, PRIYA, "attempt", code=round_["code"], language="tamil")
    result = bot.last("score")
    assert sarvam.code == "ta-IN"
    assert (result["points"], result["items"], result["tries"]) == (15, ["spoon", "plate", "cup"], 3)
    assert bot.last("notice")["say"] == "no-tries"


def test_silence_costs_no_try(scores):
    bot, play = FakeBot(), NameIt(FakeSarvam(), scores)
    act(play, bot, ROHAN, "start", language="english")
    code = bot.last("started")["code"]
    act(play, bot, ROHAN, "attempt", code=code, language="english")
    assert bot.last("notice")["say"] == "no-words"
    act(play, bot, ROHAN, "hello")
    assert bot.last("state")["tries"] == 0


# Quick Quiz


def test_speed_counts_only_with_right_answers():
    assert score(5, 10) == 100
    assert score(5, 500) == 75
    assert score(5, None) == 75
    assert score(0, 1) == 0
    assert score(3, 55) == 45 + 8


def test_quiz_gives_each_player_their_language_and_hides_the_answers(scores):
    bot, play = FakeBot(), QuickQuiz(None, scores, BANK)
    act(play, bot, ROHAN, "start", language="english")
    round_ = bot.last("started")
    assert set(round_) == {"challenge", "type", "code", "language", "ends_at", "questions"}
    act(play, bot, PRIYA, "begin", code=round_["code"], language="kannada")
    questions = bot.last("questions")
    assert questions["user"] == PRIYA and "answer" not in json.dumps(questions)
    assert all(q["question"].startswith("kannada") for q in questions["list"])
    picks = [int(q["question"].split()[1][:-1]) % 4 for q in questions["list"]]
    act(play, bot, PRIYA, "attempt", code=round_["code"], language="kannada", picks=picks)
    result = bot.last("score")
    assert (result["points"], result["right"], result["answers"]) == (100, 5, picks)
    act(play, bot, PRIYA, "attempt", code=round_["code"], language="kannada", picks=picks)
    assert bot.last("notice")["say"] == "no-tries"


def test_opening_the_questions_again_does_not_reset_the_clock(scores):
    bot, play = FakeBot(), QuickQuiz(None, scores, BANK)
    act(play, bot, ROHAN, "start", language="english")
    code = bot.last("started")["code"]
    act(play, bot, ROHAN, "begin", code=code, language="english", seconds_ago=200)
    act(play, bot, ROHAN, "begin", code=code, language="english")
    picks = [int(q["question"].split()[1][:-1]) % 4 for q in bot.last("questions")["list"]]
    act(play, bot, ROHAN, "attempt", code=code, picks=picks)
    assert bot.last("score")["points"] == 75


@pytest.mark.parametrize("picks", [None, [1], [1, 1, 1, 1, 9], [True] * 5, "11111"])
def test_broken_answers_cost_no_try(scores, picks):
    bot, play = FakeBot(), QuickQuiz(None, scores, BANK)
    act(play, bot, ROHAN, "start", language="english")
    act(play, bot, ROHAN, "attempt", code=bot.last("started")["code"], picks=picks)
    assert bot.last("notice")["say"] == "cannot-check"


def test_quiz_without_questions_says_so(scores):
    bot, play = FakeBot(), QuickQuiz(None, scores, {})
    act(play, bot, ROHAN, "start", language="english")
    assert bot.last("notice")["say"] == "not-ready" and not bot.texts


def test_the_shipped_questions_are_complete():
    if not quick_quiz.BANK_FILE.exists():
        pytest.skip("not made yet")
    bank = json.loads(quick_quiz.BANK_FILE.read_text("utf-8"))
    assert len(quick_quiz.load_bank()) == len(bank)
    for item in bank.values():
        assert item["answer"] in range(4)
        assert all(len(texts) == 5 and all(texts) for texts in item["texts"].values())


# All games together


def test_the_week_adds_the_best_of_each_game(scores):
    bot, now = FakeBot(), time.time()
    for name, points in (("name-it", 40), ("name-it", 60), ("quick-quiz", 80)):
        challenge = scores.start_challenge(GROUP, name + str(points), name, "x", "", now)
        scores.add_score(f"${name}{points}", challenge, ROHAN, points, now)
    week = NameIt(FakeSarvam(), scores).week(bot, GROUP, now)
    assert week == [{"name": "Rohan", "points": 140, "games": 2}]


def test_games_do_not_mix(scores):
    bot = FakeBot()
    quiz, name_it = QuickQuiz(None, scores, BANK), NameIt(FakeSarvam("cup", "cup"), scores)
    act(quiz, bot, ROHAN, "battle", language="english")
    code = bot.last("started")["code"]
    act(name_it, bot, PRIYA, "join", room_id="!h:x", code=code)
    notice = bot.last("notice")
    assert (notice["say"], notice["values"]) == ("other-game", {"game": "Quick Quiz"})
    act(name_it, bot, PRIYA, "attempt", code=code, language="english")
    assert not any(data["type"] == "score" for _, data in bot.activity)


def test_battle_between_groups(scores):
    bot, play = FakeBot(), QuickQuiz(None, scores, BANK)
    act(play, bot, ROHAN, "battle", language="english")
    code = bot.last("started")["code"]
    act(play, bot, PRIYA, "join", room_id="!h:x", code=code)
    act(play, bot, PRIYA, "begin", room_id="!h:x", code=code, language="tamil")
    picks = [int(q["question"].split()[1][:-1]) % 4 for q in bot.last("questions")["list"]]
    act(play, bot, PRIYA, "attempt", room_id="!h:x", code=code, picks=picks)
    play.on_tick(bot)
    board = bot.last("standings", GROUP)
    assert [(g["name"], g["points"], g["mine"]) for g in board["groups"]] == [
        ("!h:x", 33, False), (GROUP, 0, True),
    ]  # fmt: skip


# Texts


def test_bot_texts_are_the_same_on_the_screens():
    english = json.loads((REPO / "challenges/sdk/strings/en.json").read_text("utf-8"))
    assert {k[4:]: v for k, v in english.items() if k.startswith("bot.")} == TEXTS


def test_games_are_in_the_index():
    index = json.loads((REPO / "challenges/index.json").read_text("utf-8"))
    assert {item["id"]: item["title"] for item in index} == TITLES
    strings = json.loads((REPO / "challenges/sdk/strings/en.json").read_text("utf-8"))
    for item in index:  # the app shows these in its language
        assert strings[item["id"] + ".title"] == item["title"]
        assert strings[item["id"] + ".description"] == item["description"]
    assert {g.id for g in (TongueTwister, NameIt, QuickQuiz)} == set(TITLES)
    assert all((REPO / "challenges" / item["id"] / "icon.png").exists() for item in index)


def test_translations_keep_their_placeholders():
    folder = REPO / "challenges/sdk/strings"
    english = json.loads((folder / "en.json").read_text("utf-8"))
    for file in folder.glob("*.json"):
        for key, text in json.loads(file.read_text("utf-8")).items():
            assert make_languages.fits(text, english[key]), (file.name, key)
