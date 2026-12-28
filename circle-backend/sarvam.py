"""All Sarvam AI calls live here. The key comes from SARVAM_API_KEY."""

import base64
import os
import subprocess
import time

from sarvamai import SarvamAI

CLASSIFY_SECONDS = 75
MAX_AUDIO_SECONDS = 29  # Sarvam's direct speech-to-text call takes clips under 30 seconds


class Sarvam:
    def __init__(self, api_key: str | None = None, timeout: int = 60):
        self.client = SarvamAI(
            api_subscription_key=api_key or os.environ["SARVAM_API_KEY"], timeout=timeout
        )

    def chat(
        self, prompt: str, temperature: float = 1.0, max_tokens: int = 200, system: str = ""
    ) -> str:
        instructions = [{"role": "system", "content": system}] if system else []
        response = self.client.chat.completions(
            model="sarvam-105b-conversations",
            messages=[*instructions, {"role": "user", "content": prompt}],
            temperature=temperature,
            max_tokens=max_tokens,
        )
        return (response.choices[0].message.content or "").strip()

    def translate(self, text: str, target: str, source: str = "auto") -> str:
        """Word for word. The chat model above is better with slang."""
        if source == "auto":
            options = {"model": "mayura:v1", "mode": "modern-colloquial"}
            if target != "en-IN":
                options["output_script"] = "fully-native"  # no English words in between
            if len(text) > 1000:
                raise ValueError("Too long for this model")
        else:
            options = {"model": "sarvam-translate:v1", "mode": "formal"}
        response = self.client.text.translate(
            input=text, source_language_code=source, target_language_code=target, **options
        )
        return (response.translated_text or "").strip()

    def speak(self, text: str, language_code: str) -> bytes:
        response = self.client.text_to_speech.convert(
            text=text,
            language_code=language_code,
            model="bulbul:v3",
            speaker="shubh",
            output_audio_codec="mp3",
        )
        return base64.b64decode(response.audios[0])

    def transcribe(
        self, audio: bytes, language_code: str, seconds: int = MAX_AUDIO_SECONDS
    ) -> str:
        """The words in the first `seconds` of a recording."""
        response = self.client.speech_to_text.transcribe(
            file=("voice.wav", to_wav(audio, min(seconds, MAX_AUDIO_SECONDS)), "audio/wav"),
            model="saaras:v4",
            mode="verbatim",  # what was actually said, without tidying it up
            language_code=language_code,
        )
        return response.transcript.strip()

    def classify(self, file: tuple[str, bytes, str], types: list[tuple[str, str]]):
        """Finds out which of the types (name, description) a document is."""
        job = self.client.doc_ai.classify(
            file=[file],
            request={
                "config": {
                    "categories": [{"type": name, "description": text} for name, text in types]
                },
                "max_pages": 2,  # enough to recognise it
            },
        )
        deadline = time.monotonic() + CLASSIFY_SECONDS
        while True:
            status = self.client.doc_ai.get_status(job.job_id).status
            if status in ("completed", "partially_completed"):
                return self.client.doc_ai.get_results(job.job_id).result
            if status in ("failed", "rejected"):
                raise RuntimeError(f"Classifying {status}")
            if time.monotonic() > deadline:
                raise TimeoutError("Classifying took too long")
            time.sleep(1)


def to_wav(audio: bytes, seconds: int) -> bytes:
    """Converts any voice note format to 16 kHz mono WAV."""
    result = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", "pipe:0", "-t", str(seconds),
         "-ac", "1", "-ar", "16000", "-f", "wav", "pipe:1"],
        input=audio, capture_output=True, timeout=30,
    )  # fmt: skip
    if result.returncode != 0 or not result.stdout:
        raise ValueError(f"Could not read audio: {result.stderr.decode()[:200]}")
    return result.stdout
