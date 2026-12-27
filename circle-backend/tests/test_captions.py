import asyncio
import base64
import hashlib
import hmac
import json
import time
from types import SimpleNamespace

import pytest
from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

import captions

SECRET = "s" * 32


def token(secret=SECRET, exp=None, **video):
    def part(data):
        return base64.urlsafe_b64encode(data).rstrip(b"=").decode()

    payload = {"exp": exp or time.time() + 60, "video": {"roomJoin": True, **video}}
    signed = f"{part(json.dumps({'alg': 'HS256'}).encode())}.{part(json.dumps(payload).encode())}"
    return f"{signed}.{part(hmac.new(secret.encode(), signed.encode(), hashlib.sha256).digest())}"


def test_tokens():
    now = time.time()
    assert captions.is_call_member(token(), SECRET, now)
    assert captions.is_call_member(token(exp=now - 3 * 3600), SECRET, now)
    assert not captions.is_call_member(token(exp=now - 48 * 3600), SECRET, now)
    assert not captions.is_call_member(token("other"), SECRET, now)
    assert not captions.is_call_member(token(roomJoin=False), SECRET, now)
    for bad in ("", "a.b.c", "None", token().split(".")[0]):
        assert not captions.is_call_member(bad, SECRET, now)


class FakeTranslate:
    """Sarvam's chat model and translator. By default only the translator works."""

    def __init__(self, reply=None):
        self.calls, self.reply = [], reply
        self.text = self.chat = self

    async def completions(self, **request):
        if self.reply is None:
            raise RuntimeError("down")
        message = SimpleNamespace(content=self.reply)
        return SimpleNamespace(choices=[SimpleNamespace(message=message)])

    async def translate(self, **request):
        self.calls.append(request)
        if request["target_language_code"] == "ta-IN":
            raise RuntimeError("down")
        return SimpleNamespace(translated_text=f"{request['target_language_code']}: hello")


async def talk(monkeypatch, hello, script, frames=1):
    """Runs a browser, the service and a fake Sarvam. Returns what the browser gets."""
    heard, translator = [], FakeTranslate()

    async def sarvam(ws):
        heard.append((ws.request.path, ws.request.headers["api-subscription-key"]))
        async for audio in ws:
            heard.append(len(audio))
            for message in script:
                if message == "hang up":
                    await ws.close()
                    return
                await ws.send(json.dumps(message))

    async with serve(sarvam, "127.0.0.1", 0) as fake:
        monkeypatch.setattr(captions, "SPEECH_URL", f"ws://127.0.0.1:{fake.sockets[0].getsockname()[1]}/ws")
        async with serve(lambda b: captions.handle(b, translator, "key", SECRET), "127.0.0.1", 0) as service:
            async with connect(f"ws://127.0.0.1:{service.sockets[0].getsockname()[1]}") as browser:
                await browser.send(json.dumps(hello))
                got = []
                try:
                    for _ in range(frames):
                        await browser.send(b"\0" * 3200)
                        await asyncio.sleep(0.15)
                    while True:
                        got.append(json.loads(await asyncio.wait_for(browser.recv(), 0.4)))
                except TimeoutError:
                    pass
                except ConnectionClosed as closed:
                    got.append(closed.rcvd.code)
                return got, heard, translator.calls


FINAL = {"event": "transcript.final", "utterance_idx": 0, "text": "नमस्ते", "language": "hi-IN"}


def test_captions_and_translations(monkeypatch):
    script = [
        {"event": "session.begin", "request_id": "1"},
        {"event": "transcript.partial", "utterance_idx": 0, "text": "नम", "language": "hi-IN"},
        FINAL,
    ]
    hello = {"token": token(), "languages": ["en-IN", "hi-IN", "ta-IN", "xx"]}
    got, heard, calls = asyncio.run(talk(monkeypatch, hello, script))
    assert "language_code=auto" in heard[0][0] and heard[0][1] == "key" and heard[1] == 3200
    assert [(m["text"], m["final"], m.get("translations")) for m in got] == [
        ("नम", False, None),
        ("नमस्ते", True, None),
        ("नमस्ते", True, {"en-IN": "en-IN: hello"}),  # Tamil failed, English still arrives
    ]
    assert len({m["id"] for m in got}) == 1
    assert {c["target_language_code"] for c in calls} == {"en-IN", "ta-IN"}


def test_strangers_are_refused(monkeypatch):
    got, heard, _ = asyncio.run(talk(monkeypatch, {"token": token("wrong")}, []))
    assert got == [4001] and heard == []


def test_reconnects_when_sarvam_hangs_up(monkeypatch):
    got, heard, _ = asyncio.run(talk(monkeypatch, {"token": token()}, [FINAL, "hang up"], frames=2))
    assert [m["text"] for m in got] == ["नमस्ते", "नमस्ते"]
    assert len({m["id"] for m in got}) == 2


@pytest.mark.parametrize("code,expected", [("invalid_subscription_key", 1), ("inactivity_timeout", 0)])
def test_errors(monkeypatch, code, expected):
    script = [{"event": "error", "code": code, "is_fatal": True, "message": ""}, "hang up"]
    got, _, _ = asyncio.run(talk(monkeypatch, {"token": token()}, script))
    assert got == [{"error": "unavailable"}] * expected


def translate(reply, target="hi-IN", source="en-IN", text="Hey bro, how are you?"):
    translator = FakeTranslate(reply)
    speaker = captions.Speaker(None, translator, "key")
    result = asyncio.run(speaker.translate_to({"text": text, "language": source}, target))
    return result, translator.calls


def test_slang_comes_from_the_chat_model():
    assert translate("और भाई, कैसा है?") == ("और भाई, कैसा है?", [])
    assert translate('"और भाई, कैसा है?"')[0] == "और भाई, कैसा है?"
    assert translate("Hey bro!", "en-IN", "hi-IN", "और भाई!") == ("Hey bro!", [])


@pytest.mark.parametrize("reply", [None, "", "Hey bro, कैसे हो?", "और भाई\n(casual)", "क" * 500, "?!"])
def test_other_answers_fall_back_to_the_translator(reply):
    result, [call] = translate(reply)
    assert result == "hi-IN: hello"
    assert (call["model"], call["output_script"]) == ("mayura:v1", "fully-native")


def test_translator_options():
    assert "output_script" not in translate(None, "en-IN", "hi-IN")[1][0]
    assert translate(None, "hi-IN", "ur-IN")[1][0]["model"] == "sarvam-translate:v1"


def test_a_slow_chat_model_does_not_hold_up_captions(monkeypatch):
    async def slow(self, **request):
        await asyncio.sleep(5)

    monkeypatch.setattr(captions, "CHAT_SECONDS", 0.05)
    monkeypatch.setattr(FakeTranslate, "completions", slow)
    assert translate("x")[0] == "hi-IN: hello"


def test_every_language_has_a_prompt():
    for name, *_ in captions.LANGUAGES.values():
        assert name in captions.PROMPT.format(language=name)
