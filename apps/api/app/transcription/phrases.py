"""Where a caption can be cut in a script written without spaces: the phrases of Japanese, Chinese and
Thai, which are lit up and laid out as the words of other languages are.

The transcript crate's `phrases` (apps/engine/transcript) is the same rule with the same BudouX models,
and both are held to apps/engine/testdata/phrases.json.
"""

import re
from functools import cache

import budoux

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


def join(words: list[str]) -> str:
    """Words as they are written one after the other, with a space where the script has one (the
    crate's `text::join`)."""
    text = ""
    for word in words:
        spaced = text and word and not (_UNSPACED.match(text[-1]) and _UNSPACED.match(word[0]))
        text += f" {word}" if spaced else word
    return text.strip()
