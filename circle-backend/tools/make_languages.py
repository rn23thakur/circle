"""Prepares everything that Circle shows in ten languages. Run it before deploying, with
./scripts/make-languages.sh. While the app runs, it only reads the files made here.

- app:   the app's own texts, fluffychat/lib/l10n/intl_*.arb
- games: the texts of the challenge screens, challenges/sdk/strings/*.json
- quiz:  the questions of Quick Quiz, circle-backend/challenges/quiz.json

It only fills in what is missing, so you can correct a text by hand, stop at any time, and
run it again after adding new texts.
"""

import argparse
import json
import random
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from captions import LANGUAGES as SCRIPTS
from challenges.game import LANGUAGES
from sarvam import Sarvam
from text_checks import share_in_script

ROOT = Path(__file__).resolve().parents[2]
ARB = ROOT / "fluffychat/lib/l10n"
STRINGS = ROOT / "challenges/sdk/strings"
QUIZ = ROOT / "circle-backend/challenges/quiz.json"

# hi: ("hindi", "hi-IN")
CODES = {code[:2]: (name, code) for name, (code, _, _) in LANGUAGES.items() if name != "english"}

BATCH = 25  # texts in one request
WORKERS = 3
REQUESTS_PER_MINUTE = 35  # Sarvam allows 40 to the chat model on the smallest plan

TEXTS_PROMPT = """Translate the texts of a family and friends chat app into {language}.

- Short, simple and friendly, as in other popular apps. Use the respectful form of "you".
- Write in the {language} script. Common app words such as chat, video, link or PIN can stay \
the English word, written in the {language} script. "Circle" is the app's name and stays "Circle".
- Everything in curly braces is code. Keep {{name}} exactly. In {{count, plural, =1{{1 file}} \
other{{{{count}} files}}}} translate only the words "file" and "files".
- Reply with a JSON object with the same keys and the translated texts. Nothing else."""

TOPICS = [
    "animals and nature", "Indian food and spices", "festivals and traditions of India",
    "geography of India", "geography of the world", "space and simple science",
    "the human body and health", "cricket and other sports, only rules and equipment",
    "history and monuments of India", "everyday things and how they work",
]  # fmt: skip

QUIZ_PROMPT = """Write {count} quiz questions about {topic} for Indian families, from children to \
grandparents.

- One clearly right answer and three clearly wrong ones. No trick questions.
- Only facts that every school book agrees on, and that never change. No records, prices, dates of \
events, living people or "most popular".
- They must also work when translated, so no spelling, rhymes or word play.
- Questions of at most 15 words, options of at most 4 words.
- Reply with a JSON list like [{{"question": "...", "right": "...", "wrong": ["...", "...", "..."]}}].
{avoid}"""

CHECK_PROMPT = """Answer this quiz question. Reply with only the number of the right option, or 0 if \
none or more than one is right.

{question}
{options}"""


class Pace:
    """Keeps below Sarvam's limit."""

    def __init__(self, per_minute: int):
        self.gap, self.next = 60 / per_minute, 0.0

    def wait(self) -> None:
        now = time.monotonic()
        at = max(now, self.next)
        self.next = at + self.gap
        time.sleep(at - now)


def read_json(reply: str):
    """The model sometimes puts ``` around its answer."""
    start = min((i for i in (reply.find("{"), reply.find("[")) if i >= 0), default=-1)
    end = max(reply.rfind("}"), reply.rfind("]"))
    if start < 0 or end < start:
        raise ValueError("No JSON in the answer")
    return json.loads(reply[start : end + 1])


# Texts with code in them, for example: {count, plural, =1{1 file} other{{count} files}}


def skeleton(text: str):
    """The code in a text without its words, to check that a translation kept it.

    Raises ValueError if the braces are broken, which would break the build of the app.
    """
    parts, i = [], 0
    while i < len(text):
        if text[i] == "}":
            raise ValueError("Brace closed but never opened")
        if text[i] != "{":
            i += 1
            continue
        end = closing(text, i)
        inside = text[i + 1 : end]
        choice = re.fullmatch(r"\s*(\w+)\s*,\s*(plural|select)\s*,(.*)", inside, re.S)
        if choice:
            parts.append((choice[1], choice[2], tuple(sorted(cases(choice[3])))))
        elif re.fullmatch(r"\w+", inside):
            parts.append(inside)
        else:
            raise ValueError(f"Unknown code: {inside}")
        i = end + 1
    return sorted(map(repr, parts))


def closing(text: str, start: int) -> int:
    depth = 0
    for i in range(start, len(text)):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        if depth == 0:
            return i
    raise ValueError("Brace opened but never closed")


def cases(text: str):
    """For =1{1 file} other{{count} files}: the name of each case and the code in it."""
    i = 0
    while text[i:].strip():
        name = re.match(r"\s*(=?\w+)\s*\{", text[i:])
        if not name:
            raise ValueError("Text between the cases")
        start = i + name.end() - 1
        end = closing(text, start)
        yield name[1], repr(skeleton(text[start + 1 : end]))
        i = end + 1


def words(text: str) -> str:
    """The text without its code."""
    text = re.sub(r"\{\s*\w+\s*,\s*(plural|select)\s*,", " ", text)
    text = re.sub(r"(=\d+|\b(zero|one|two|few|many|other))\s*\{", " ", text)
    return re.sub(r"\{\w+\}|[{}]", " ", text)


def is_good(translation, english: str, language_code: str) -> bool:
    if not isinstance(translation, str) or not translation.strip():
        return False
    try:
        if skeleton(translation) != skeleton(english):
            return False
    except ValueError:
        return False
    if translation.count("\n") != english.count("\n"):
        return False
    return share_in_script(words(translation), language_code) >= 0.5


def needs_words(text: str) -> bool:
    """Whether there is anything to translate, unlike in "{size}" or "OK"."""
    return len(re.findall(r"[A-Za-z]", words(text))) > 2


class Maker:
    def __init__(self, sarvam, per_minute: int = REQUESTS_PER_MINUTE):
        self.sarvam = sarvam
        self.pace = Pace(per_minute)

    def chat(self, prompt: str, system: str = "", temperature: float = 0.2) -> str:
        for attempt in range(4):
            self.pace.wait()
            try:
                return self.sarvam.chat(
                    prompt, temperature=temperature, max_tokens=8000, system=system
                )
            except Exception as error:
                if attempt == 3 or getattr(error, "status_code", 0) in (401, 402, 403):
                    raise
                time.sleep(10 * (attempt + 1))
        raise AssertionError

    def translate_batch(self, texts: dict[str, str], language: str) -> dict[str, str]:
        name, code = CODES[language]
        system = TEXTS_PROMPT.format(language=name.title())
        good: dict[str, str] = {}
        for _ in range(2):  # once more for those which weren't good
            left = {key: text for key, text in texts.items() if key not in good}
            if not left:
                break
            try:
                reply = read_json(self.chat(json.dumps(left, ensure_ascii=False), system))
            except ValueError:
                continue
            if isinstance(reply, dict):
                good |= {k: reply[k] for k in left if is_good(reply.get(k), left[k], code)}
        return good

    def fill(self, english: dict[str, str], done: dict[str, str], language: str, save) -> None:
        """Translates what is missing in `done`, and saves after each batch."""
        missing = [k for k, text in english.items() if k not in done and needs_words(text)]
        batches = [missing[i : i + BATCH] for i in range(0, len(missing), BATCH)]
        if not missing:
            return
        name = CODES[language][0].title()
        with ThreadPoolExecutor(WORKERS) as pool:
            results = pool.map(
                lambda keys: self.translate_batch({k: english[k] for k in keys}, language), batches
            )
            for number, result in enumerate(results, 1):
                done |= result
                save(done)
                print(f"  {name}: {number}/{len(batches)}", end="\r", flush=True)
        left = sum(key not in done for key in missing)
        print(f"  {name}: {len(missing) - left} texts" + (f", {left} stay English" if left else ""))

    # The app and the challenge screens

    def app(self) -> None:
        template = json.loads((ARB / "intl_en.arb").read_text("utf-8"))
        english = {k: v for k, v in template.items() if not k.startswith("@")}
        for language in CODES:
            path = ARB / f"intl_{language}.arb"
            old = json.loads(path.read_text("utf-8")) if path.exists() else {}
            # Keep what is there, unless it no longer fits the English text
            done = {
                k: v for k, v in old.items() if k in english and v != english[k] and fits(v, english[k])
            }

            def save(texts, path=path, language=language):
                write(path, {"@@locale": language, **{k: texts[k] for k in english if k in texts}})

            save(done)
            self.fill(english, done, language, save)

    def games(self) -> None:
        english = json.loads((STRINGS / "en.json").read_text("utf-8"))
        for language in CODES:
            path = STRINGS / f"{language}.json"
            done = json.loads(path.read_text("utf-8")) if path.exists() else {}
            done = {k: v for k, v in done.items() if k in english and fits(v, english[k])}

            def save(texts, path=path):
                write(path, {k: texts[k] for k in english if k in texts})

            save(done)
            self.fill(english, done, language, save)

    # The quiz

    def quiz(self, wanted: int) -> None:
        bank = json.loads(QUIZ.read_text("utf-8")) if QUIZ.exists() else {}
        rounds = 0
        while len(bank) < wanted and rounds < 4 * len(TOPICS):
            topic = TOPICS[rounds % len(TOPICS)]
            rounds += 1
            for item in self.new_questions(topic, [q["texts"]["english"][0] for q in bank.values()]):
                if len(bank) >= wanted:
                    break
                key = f"q{max((int(k[1:]) for k in bank), default=0) + 1}"
                bank[key] = item
                write(QUIZ, bank)
            print(f"  Questions: {len(bank)}/{wanted}", end="\r", flush=True)
        print()
        # Sarvam Translate does the languages. It is a different model than the writer
        jobs = [
            (key, name, code)
            for key in bank
            for name, code in CODES.values()
            if name not in bank[key]["texts"]
        ]
        for number, (key, name, code) in enumerate(jobs, 1):
            texts = self.translate_question(bank[key]["texts"]["english"], code)
            if texts:
                bank[key]["texts"][name] = texts
                write(QUIZ, bank)
            print(f"  Translations: {number}/{len(jobs)}", end="\r", flush=True)
        ready = sum(item["texts"].keys() >= LANGUAGES.keys() for item in bank.values())
        print(f"\n  {ready} of {len(bank)} questions are ready in all languages")

    def new_questions(self, topic: str, known: list[str]) -> list[dict]:
        avoid = "- Don't ask these again: " + " | ".join(known[-40:]) if known else ""
        prompt = QUIZ_PROMPT.format(count=8, topic=topic, avoid=avoid)
        try:
            items = read_json(self.chat(prompt, temperature=0.9))
        except ValueError:
            return []
        good = []
        for item in items if isinstance(items, list) else []:
            question = self.check_question(item)
            if question and question["texts"]["english"][0] not in known:
                good.append(question)
        return good

    def check_question(self, item) -> dict | None:
        """Mixes the options, and lets the model answer without knowing what it wrote."""
        try:
            question = item["question"].strip()
            right, wrong = str(item["right"]).strip(), [str(w).strip() for w in item["wrong"]]
        except (KeyError, TypeError, AttributeError):
            return None
        options = [right, *wrong]
        if (
            len(options) != 4
            or len({o.casefold() for o in options}) != 4
            or not all(0 < len(o) <= 40 for o in options)
            or not 10 <= len(question) <= 150
            or "\n" in question
        ):
            return None
        random.shuffle(options)
        answer = options.index(right)
        prompt = CHECK_PROMPT.format(
            question=question, options="\n".join(f"{i}. {o}" for i, o in enumerate(options, 1))
        )
        for _ in range(2):
            if re.findall(r"\d+", self.chat(prompt, temperature=0.3))[:1] != [str(answer + 1)]:
                return None
        return {"answer": answer, "texts": {"english": [question, *options]}}

    def translate_question(self, english: list[str], code: str) -> list[str] | None:
        def translate(text: str) -> str:
            for attempt in range(4):
                self.pace.wait()
                try:
                    return self.sarvam.translate(text, code, source="en-IN")
                except Exception as error:
                    if attempt == 3 or getattr(error, "status_code", 0) in (401, 402, 403):
                        raise
                    time.sleep(10 * (attempt + 1))
            return ""

        def good(texts: list[str]) -> bool:
            return (
                len(texts) == 5
                and all(texts)
                and len({t.casefold() for t in texts[1:]}) == 4
                and share_in_script(texts[0], code) >= 0.7
            )

        # All together, so that the options fit the question. One by one if lines got lost
        texts = [line.strip() for line in translate("\n".join(english)).splitlines() if line.strip()]
        if not good(texts):
            texts = [" ".join(translate(text).split()) for text in english]
        return texts if good(texts) else None


def fits(translation, english: str) -> bool:
    try:
        return isinstance(translation, str) and skeleton(translation) == skeleton(english)
    except ValueError:
        return False


def write(path: Path, data: dict) -> None:
    """Never leaves half a file behind."""
    new = path.with_suffix(".new")
    new.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", "utf-8")
    new.replace(path)


PARTS = ["games", "quiz", "app"]


def read_options(arguments: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    # Not with `choices`, which refuses an empty list
    parser.add_argument("what", nargs="*", metavar="app|games|quiz", help="everything if left out")
    parser.add_argument("--questions", type=int, default=50)
    options = parser.parse_args(arguments)
    if unknown := set(options.what) - set(PARTS):
        parser.error(f"unknown: {', '.join(sorted(unknown))}")
    options.what = options.what or PARTS
    return options


def main() -> None:
    options = read_options()
    maker = Maker(Sarvam(timeout=180))
    try:
        for what in options.what:
            print({"app": "App", "games": "Challenge screens", "quiz": "Quick Quiz"}[what])
            maker.quiz(options.questions) if what == "quiz" else getattr(maker, what)()
    except KeyboardInterrupt:
        sys.exit("\nStopped. Run it again to continue where it was.")
    except Exception as error:
        print(f"\nStopped: {error}", file=sys.stderr)
        sys.exit("What is done is saved. Run it again to continue.")


assert {code for _, code in CODES.values()} <= SCRIPTS.keys()

if __name__ == "__main__":
    main()
