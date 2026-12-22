//! Where sentences and clauses end, from punctuation alone: the same in every language, with no
//! list of words.

use crate::Word;

/// The marks that end a sentence, in the scripts the speech models write.
const SENTENCE_ENDS: &[char] = &[
    '.', '!', '?', '…', '。', '！', '？', '؟', '।', '۔', '։', '።',
];
/// The marks that end a clause inside a sentence.
const CLAUSE_ENDS: &[char] = &[',', ';', ':', '—', '–', '、', '，', '；', '：', '،'];
/// What may follow a word's last mark: closing quotes and brackets.
const CLOSERS: &[char] = &['"', '\'', ')', ']', '”', '’', '»', '」', '』', '）'];

/// The letters and marks of the scripts written without spaces between words: Thai, Lao, Burmese,
/// Khmer, Chinese and Japanese (Korean has spaces).
pub fn is_unspaced(c: char) -> bool {
    matches!(c,
        '\u{0E00}'..='\u{0EFF}'
        | '\u{1000}'..='\u{109F}'
        | '\u{1780}'..='\u{17FF}'
        | '\u{3000}'..='\u{30FF}'
        | '\u{31F0}'..='\u{31FF}'
        | '\u{3400}'..='\u{4DBF}'
        | '\u{4E00}'..='\u{9FFF}'
        | '\u{F900}'..='\u{FAFF}'
        | '\u{FF00}'..='\u{FF9F}'
        | '\u{20000}'..='\u{3FFFF}')
}

/// Whether a space is written between two words that follow one another: not where both sides are
/// of a script that has none.
pub fn spaced(before: &str, after: &str) -> bool {
    !(before.chars().next_back().is_some_and(is_unspaced)
        && after.chars().next().is_some_and(is_unspaced))
}

/// Words as they are written one after the other, with a space where the script has one.
pub fn join<'a>(words: impl IntoIterator<Item = &'a str>) -> String {
    let mut text = String::new();
    for word in words {
        if !text.is_empty() && spaced(&text, word) {
            text.push(' ');
        }
        text.push_str(word);
    }
    text
}

/// A word's text up to its last mark, past any closing quotes and brackets.
fn bare(word: &Word) -> &str {
    word.text.trim_end_matches(CLOSERS)
}

/// Whether a word ends a sentence: "here.”" does, "U.S." does not (its dots are inside it).
pub fn ends_sentence(word: &Word) -> bool {
    let text = bare(word);
    text.ends_with(SENTENCE_ENDS) && !text.trim_end_matches(SENTENCE_ENDS).contains('.')
}

/// Whether a word ends a clause inside a sentence: "said,".
pub fn ends_clause(word: &Word) -> bool {
    bare(word).ends_with(CLAUSE_ENDS)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn words_are_joined_as_their_script_writes_them() {
        assert_eq!(join(["one", "two"]), "one two");
        assert_eq!(
            join(["没有", "声音，", "你也能", "看懂。"]),
            "没有声音，你也能看懂。"
        );
        assert_eq!(
            join(["音が", "なくても、", "読めます。"]),
            "音がなくても、読めます。"
        );
        assert_eq!(join(["คุณ", "อ่าน", "ได้"]), "คุณอ่านได้");
        // Korean has spaces, and so does a word of another script inside Chinese.
        assert_eq!(join(["소리", "없이도"]), "소리 없이도");
        assert_eq!(
            join(["打开", "OpenCaptions", "看看"]),
            "打开 OpenCaptions 看看"
        );
        assert_eq!(join([]), "");
    }
}
