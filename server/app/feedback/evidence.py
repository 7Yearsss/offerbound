"""Quotes the Judge gives as evidence must really be in the answer. Both sides are normalized first, so case,
punctuation and width differences (e.g. full-width characters from Chinese input) don't matter."""

import re
import unicodedata

_NON_WORD = re.compile(r"[^\w]+|_+")


def normalize(text: str | None) -> str:
    if not text:
        return ""
    folded = unicodedata.normalize("NFKC", text).lower()
    return _NON_WORD.sub(" ", folded).strip()


def is_quote_of(quote: str | None, answer: str) -> bool:
    q = normalize(quote)
    if len(q.replace(" ", "")) < 4:
        return False
    return q in normalize(answer)
