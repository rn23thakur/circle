"""Checks of what a language model wrote."""

import unicodedata

from captions import LANGUAGES


def share_in_script(text: str, language: str) -> float:
    """How many of the letters belong to the language's script, from 0 to 1."""
    _, first, last = LANGUAGES[language]
    letters = [c for c in text if unicodedata.category(c)[0] == "L"]
    return sum(first <= c <= last for c in letters) / len(letters) if letters else 0.0
