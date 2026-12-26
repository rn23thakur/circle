"""All Sarvam AI calls live here. The key comes from SARVAM_API_KEY."""

import base64
import os
import subprocess

from sarvamai import SarvamAI

MAX_AUDIO_SECONDS = 29  # Sarvam's direct speech-to-text call takes clips under 30 seconds


class Sarvam:
    def __init__(self, api_key: str | None = None):
        self.client = SarvamAI(
            api_subscription_key=api_key or os.environ["SARVAM_API_KEY"], timeout=60
        )

    def chat(self, prompt: str) -> str:
        response = self.client.chat.completions(
            model="sarvam-105b-conversations",
            messages=[{"role": "user", "content": prompt}],
            temperature=1.0,
            max_tokens=200,
        )
        return (response.choices[0].message.content or "").strip()

    def speak(self, text: str, language_code: str) -> bytes:
        response = self.client.text_to_speech.convert(
            text=text,
            language_code=language_code,
            model="bulbul:v3",
            speaker="shubh",
            output_audio_codec="mp3",
        )
        return base64.b64decode(response.audios[0])

    def transcribe(self, audio: bytes, language_code: str) -> str:
        response = self.client.speech_to_text.transcribe(
            file=("voice.wav", to_wav(audio), "audio/wav"),
            model="saaras:v4",
            mode="verbatim",  # what was actually said, without tidying it up
            language_code=language_code,
        )
        return response.transcript.strip()


def to_wav(audio: bytes) -> bytes:
    """Converts any voice note format to 16 kHz mono WAV."""
    result = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", "pipe:0", "-t", str(MAX_AUDIO_SECONDS),
         "-ac", "1", "-ar", "16000", "-f", "wav", "pipe:1"],
        input=audio, capture_output=True, timeout=30,
    )  # fmt: skip
    if result.returncode != 0 or not result.stdout:
        raise ValueError(f"Could not read audio: {result.stderr.decode()[:200]}")
    return result.stdout
