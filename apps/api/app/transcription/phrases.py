"""Where a caption can be cut in a script written without spaces: the phrases of Japanese, Chinese and
Thai, which are lit up and laid out as the words of other languages are.

The transcript crate's `phrases` (apps/engine/transcript) is the same rule with the same BudouX models,
and both are held to apps/engine/testdata/phrases.json.
"""

import re
from functools import cache

import budoux

from app.models.schemas import Word

_THAI = re.compile("[\u0e00-\u0e7f]")
_KANA = re.compile("[\u3041-\u30fa]")
# Thai, Lao, Burmese, Khmer, Chinese and Japanese: the crate's `text::is_unspaced`.
_UNSPACED = re.compile(
    "[\u0e00-\u0eff\u1000-\u109f\u1780-\u17ff\u3000-\u30ff\u31f0-\u31ff\u3400-\u4dbf"
    "\u4e00-\u9fff\uf900-\ufaff\uff00-\uff9f\U00020000-\U0003ffff]"
)


@cache
def _parser(script: str) -> budoux.Parser:
    return {
        "th": budoux.load_default_thai_parser,
        "ja": budoux.load_default_japanese_parser,
        "zh-Hant": budoux.load_default_traditional_chinese_parser,
        "zh": budoux.load_default_simplified_chinese_parser,
    }[script]()


def _script(text: str, language: str) -> str | None:
    if _THAI.search(text):
        return "th"
    if language == "ja" or _KANA.search(text):
        return "ja"
    if not _UNSPACED.search(text):
        return None
    return "zh-Hant" if language.startswith(("zh-Hant", "zh-TW", "zh-HK")) else "zh"


def cuts(run: str, whole: str, language: str = "") -> list[int]:
    """Where the phrases of `run` (text with no spaces) begin, the first left out. `whole` is the text
    the run is from, which says the language better than a few letters do."""
    script = _script(whole, language)
    if script is None:
        return []
    # Letters and figures of a spaced script stay together, whatever surrounds them.
    return [
        i
        for i in _parser(script).parse_boundaries(run)
        if _UNSPACED.match(run[i - 1]) or _UNSPACED.match(run[i])
    ]


def spaced(before: str, after: str) -> bool:
    """Whether a space is written between two words that follow one another (the crate's
    `text::spaced`)."""
    return not (_UNSPACED.match(before[-1:]) and _UNSPACED.match(after[:1]))


def join(words: list[str]) -> str:
    """Words as they are written one after the other, with a space where the script has one (the
    crate's `text::join`)."""
    text = ""
    for word in words:
        text += f" {word}" if text and spaced(text, word) else word
    return text.strip()


# The pause that parts two words whatever their letters say (the crate's `tokens::PAUSE_S`).
_PAUSE_S = 0.8


def regroup(words: list[Word], language: str = "") -> list[Word]:
    """Words of a script written without spaces made into its phrases, whatever a speech model made of
    them: one word a character (Whisper), or a sentence in one. Words with no pause between them are
    read as one run, in which a word's time is shared evenly by its characters. The transcript crate's
    `phrases::regroup` is the same rule, held to apps/engine/testdata/regroup.json."""
    whole = join([w.text for w in words])
    runs: list[list[Word]] = []
    for word in words:
        last = runs[-1][-1] if runs else None
        if last is None or spaced(last.text, word.text) or word.start - last.end >= _PAUSE_S:
            runs.append([])
        runs[-1].append(word)
    return [phrase for run in runs for phrase in _phrases_of(run, whole, language)]


def _phrases_of(run: list[Word], whole: str, language: str) -> list[Word]:
    text = "".join(w.text for w in run)
    edges = cuts(text, whole, language)
    if len(run) < 2 and not edges:
        return run
    # Each character with when it is said and how sure the model was of its word.
    chars: list[tuple[float, float, float]] = []
    for word in run:
        step = (word.end - word.start) / len(word.text)
        chars += [
            (word.start + i * step, word.start + (i + 1) * step, word.confidence)
            for i in range(len(word.text))
        ]
    spans = zip([0, *edges], [*edges, len(chars)], strict=True)
    return [
        Word(
            text=text[a:b],
            start=chars[a][0],
            end=chars[b - 1][1],
            confidence=min(1.0, sum(c[2] for c in chars[a:b]) / (b - a)),
        )
        for a, b in spans
    ]
