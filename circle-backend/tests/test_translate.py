"""Message translation, and the tool that prepares the ten languages."""

import json
from pathlib import Path

import pytest
from tools import make_languages
from tools.make_languages import Maker, fits, is_good
from translate import Translator


class FakeSarvam:
    def __init__(self, *replies, backup="नमस्ते दोस्त"):
        self.replies, self.backup, self.calls = list(replies), backup, []

    def chat(self, prompt, **options):
        self.calls.append("chat")
        reply = self.replies.pop(0)
        if isinstance(reply, Exception):
            raise reply
        return reply(prompt) if callable(reply) else reply

    def translate(self, text, target, source="auto"):
        self.calls.append("translate")
        if isinstance(self.backup, Exception):
            raise self.backup
        return self.backup


def test_message_is_translated_once_for_the_whole_group():
    sarvam = FakeSarvam("नमस्ते, कैसे हो?")
    translator = Translator(sarvam)
    request = json.dumps({"text": "Hello, how are you?", "language": "hi-IN"}).encode()
    assert [translator.answer(request) for _ in range(3)] == [{"text": "नमस्ते, कैसे हो?"}] * 3
    assert sarvam.calls == ["chat"]


def test_message_in_the_same_language_has_no_translation():
    assert Translator(FakeSarvam("=")).translate("kal milte hain", "hi-IN") is None


@pytest.mark.parametrize("reply", [RuntimeError("limit"), "This means: hello", "नमस्ते " * 60])
def test_translator_helps_when_the_chat_model_fails(reply):
    sarvam = FakeSarvam(reply)
    assert Translator(sarvam).translate("Hello", "hi-IN") == "नमस्ते दोस्त"
    assert sarvam.calls == ["chat", "translate"]


def test_failures_are_not_remembered():
    sarvam = FakeSarvam(RuntimeError(), "नमस्ते", backup=RuntimeError())
    translator = Translator(sarvam)
    with pytest.raises(RuntimeError):
        translator.translate("Hello", "hi-IN")
    assert translator.translate("Hello", "hi-IN") == "नमस्ते"


@pytest.mark.parametrize("language, text", [("xx-IN", "Hi"), ("hi-IN", "x" * 3001), ("hi-IN", 5)])
def test_bad_requests(language, text):
    with pytest.raises(ValueError):
        Translator(FakeSarvam()).answer(json.dumps({"text": text, "language": language}).encode())


FILES = "{count, plural, =1{1 file} other{{count} files}}"


@pytest.mark.parametrize("text", [
    "{count, plural, =1{1 फ़ाइल} other{{count} फ़ाइलें}}",
])  # fmt: skip
def test_good_translations(text):
    assert is_good(text, FILES, "hi-IN")


@pytest.mark.parametrize("text", [
    "{count, plural, =1{1 फ़ाइल} other{{count} फ़ाइलें}",  # a brace is missing
    "{गिनती, plural, =1{1 फ़ाइल} other{{count} फ़ाइलें}}",  # the name was translated
    "{count, plural, =1{1 फ़ाइल} other{फ़ाइलें}}",  # the number is gone
    "फ़ाइलें", FILES, "", None,
])  # fmt: skip
def test_translations_that_would_break_the_app(text):
    assert not is_good(text, FILES, "hi-IN")


@pytest.fixture
def folders(tmp_path, monkeypatch):
    for name in ("ARB", "STRINGS"):
        (tmp_path / name).mkdir()
        monkeypatch.setattr(make_languages, name, tmp_path / name)
    monkeypatch.setattr(make_languages, "QUIZ", tmp_path / "quiz.json")
    monkeypatch.setattr(make_languages, "CODES", {"hi": ("hindi", "hi-IN")})
    monkeypatch.setattr(make_languages.time, "sleep", lambda _: None)
    return tmp_path


def test_options():
    assert make_languages.read_options([]).what == ["games", "quiz", "app"]
    assert make_languages.read_options(["quiz", "--questions", "80"]).questions == 80
    assert make_languages.read_options(["app"]).what == ["app"]
    with pytest.raises(SystemExit):
        make_languages.read_options(["films"])


def test_app_texts_keep_corrections_and_skip_bad_ones(folders):
    write = make_languages.write
    write(folders / "ARB/intl_en.arb", {
        "@@locale": "en", "hello": "Hello there", "@hello": {}, "bye": "Goodbye {name}",
        "size": "{size}", "good": "Good morning",
    })  # fmt: skip
    write(folders / "ARB/intl_hi.arb", {"@@locale": "hi", "hello": "मेरा अपना"})
    bad = json.dumps({"bye": "अलविदा {नाम}", "good": "सुप्रभात"})
    sarvam = FakeSarvam(f"```json\n{bad}\n```", json.dumps({"bye": "अलविदा {name}"}))
    Maker(sarvam, 6000).app()
    expected = {"@@locale": "hi", "hello": "मेरा अपना", "bye": "अलविदा {name}", "good": "सुप्रभात"}
    made = folders / "ARB/intl_hi.arb"
    assert json.loads(made.read_text("utf-8")) == expected
    Maker(FakeSarvam(), 6000).app()  # nothing left to ask for
    assert json.loads(made.read_text("utf-8")) == expected


def test_quiz_keeps_only_what_the_model_answers_the_same(folders, monkeypatch):
    items = [
        {"question": f"Which animal is number {i}?", "right": "Cow", "wrong": ["Cat", "Dog", "Ant"]}
        for i in range(2)
    ]

    def right(prompt):
        return next(line[0] for line in prompt.splitlines() if line.endswith(". Cow"))

    sarvam = FakeSarvam(json.dumps(items), "0", right, right)
    monkeypatch.setattr(sarvam, "translate", lambda *_, **__: "कौन सा जानवर?\nगाय\nबिल्ली\nकुत्ता\nचींटी")
    monkeypatch.setattr(make_languages, "LANGUAGES", {"hindi": 0, "english": 0})
    Maker(sarvam, 6000).quiz(1)
    bank = json.loads((folders / "quiz.json").read_text("utf-8"))
    assert list(bank) == ["q1"]
    english = bank["q1"]["texts"]["english"]
    assert english[0] == "Which animal is number 1?" and english[1 + bank["q1"]["answer"]] == "Cow"
    assert len(bank["q1"]["texts"]["hindi"]) == 5


def test_translations_in_the_app_do_not_break_its_build():
    folder = Path(__file__).parents[2] / "fluffychat/lib/l10n"
    english = json.loads((folder / "intl_en.arb").read_text("utf-8"))
    for language in make_languages.CODES:
        path = folder / f"intl_{language}.arb"
        for key, text in json.loads(path.read_text("utf-8")).items():
            if not key.startswith("@") and key in english:
                assert fits(text, english[key]), (language, key)
