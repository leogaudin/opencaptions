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
