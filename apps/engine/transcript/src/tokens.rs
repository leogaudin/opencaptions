//! A speech model's output made into a transcript: its pieces (Parakeet's SentencePiece pieces, or
//! Omnilingual's characters between space tokens), each timed, joined into words, and the words into
//! segments that end at a sentence's end, or at a pause when the model writes no punctuation. The phone and the
//! agent run this; the server's `sherpa.py` mirrors it, and both are held to
//! `apps/engine/testdata/token-words.json`.

use serde::Deserialize;
use serde_json::{Map, json};

use crate::phrases::cuts;
use crate::text::ends_sentence;
use crate::{Segment, Word};

/// A piece of text with when it was said, in seconds, and how sure the model was of it, 0 to 1.
#[derive(Clone, Debug, Deserialize)]
pub struct Token {
    pub text: String,
    pub start: f32,
    pub end: f32,
    pub confidence: f32,
}

/// Pieces joined into words, each ending no later than the next begins. A leading space (or the
/// SentencePiece mark ▁) starts a word, and so does a piece of nothing but that mark: the piece
/// after it begins the word. A run in a script written without spaces is parted into its phrases
/// (`phrases::cuts`). An empty piece and a special one (`<blank>`) are skipped. A word's
/// confidence is the geometric mean of its pieces'.
pub fn words(tokens: &[Token]) -> Vec<Word> {
    // Whether the next piece begins a word.
    let mut boundary = true;
    let mut open: Vec<Vec<Piece>> = vec![];
    for token in tokens {
        let piece = token.text.replace('▁', " ");
        let text = piece.trim();
        if text.is_empty() || (text.starts_with('<') && text.ends_with('>')) {
            boundary |= piece.starts_with(' ');
            continue;
        }
        let next = Piece {
            text: text.to_owned(),
            start: token.start,
            end: token.end,
            log: f64::from(token.confidence.max(1e-9)).ln(),
        };
        match open.last_mut() {
            Some(word) if !boundary && !piece.starts_with(' ') => word.push(next),
            _ => {
                open.push(vec![next]);
                boundary = false;
            }
        }
    }
    let said: Vec<String> = open.iter().map(|word| text_of(word)).collect();
    let whole = said.join(" ");
    let mut words: Vec<Word> = open
        .into_iter()
        .zip(&said)
        .flat_map(|(pieces, text)| parted(pieces, &cuts(text, &whole, "")))
        .map(|pieces| {
            let start = pieces[0].start.max(0.0);
            let log = pieces.iter().map(|p| p.log).sum::<f64>() / pieces.len() as f64;
            Word {
                text: text_of(&pieces),
                start,
                end: pieces[pieces.len() - 1].end.max(start),
                rest: Map::from_iter([("confidence".to_owned(), json!(log.exp().clamp(0.0, 1.0)))]),
            }
        })
        .collect();
    separate(&mut words);
    words
}

/// A piece on its way into a word.
struct Piece {
    text: String,
    start: f32,
    end: f32,
    log: f64,
}

fn text_of(pieces: &[Piece]) -> String {
    pieces.iter().map(|p| p.text.as_str()).collect()
}

/// A run of pieces parted at `cuts` (character positions), each at the first piece to begin there or
/// after: a piece has one time, so it is never parted itself.
fn parted(pieces: Vec<Piece>, cuts: &[usize]) -> Vec<Vec<Piece>> {
    let mut words: Vec<Vec<Piece>> = vec![];
    let (mut at, mut cuts) = (0, cuts.iter().peekable());
    for piece in pieces {
        let mut begins = words.is_empty();
        while cuts.next_if(|&&cut| cut <= at).is_some() {
            begins = true;
        }
        at += piece.text.chars().count();
        match words.last_mut() {
            Some(word) if !begins => word.push(piece),
            _ => words.push(vec![piece]),
        }
    }
    words
}

/// The pause that ends a segment when the words have no sentence ends to end it at.
pub const PAUSE_S: f32 = 0.8;

/// Words made into segments, numbered from 1, each ending at a sentence's end
/// (`text::ends_sentence`), the words after the last one forming the last. A model that writes no
/// punctuation (Omnilingual ASR) leaves no sentence ends at all: then a segment ends where the next
/// word starts `PAUSE_S` or more after one ends. Every word first ends no later than the next
/// begins: windows decoded apart can overlap by a piece.
pub fn segments(mut words: Vec<Word>) -> Vec<Segment> {
    separate(&mut words);
    let punctuated = words.iter().any(ends_sentence);
    let next_starts: Vec<Option<f32>> = (0..words.len())
        .map(|i| words.get(i + 1).map(|w| w.start))
        .collect();
    let mut segments = vec![];
    let mut current = vec![];
    for (word, next) in words.into_iter().zip(next_starts) {
        let ends = if punctuated {
            ends_sentence(&word)
        } else {
            next.is_some_and(|start| start - word.end >= PAUSE_S)
        };
        current.push(word);
        if ends {
            let id = (segments.len() + 1).to_string();
            segments.push(Segment::new(id, std::mem::take(&mut current)));
        }
    }
    if !current.is_empty() {
        segments.push(Segment::new((segments.len() + 1).to_string(), current));
    }
    segments
}

/// Ends each word no later than the next one starts.
fn separate(words: &mut [Word]) {
    for i in 1..words.len() {
        let next = words[i].start;
        let word = &mut words[i - 1];
        if word.end > next {
            word.end = word.start.max(next);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn fixture() -> Value {
        serde_json::from_str(include_str!("../../testdata/token-words.json")).unwrap()
    }

    fn token(text: &str, start: f32, end: f32) -> Token {
        Token {
            text: text.into(),
            start,
            end,
            confidence: 1.0,
        }
    }

    #[test]
    fn the_shared_cases_of_tokens_and_words_hold() {
        for case in fixture()["cases"].as_array().unwrap() {
            let tokens: Vec<Token> = serde_json::from_value(case["tokens"].clone()).unwrap();
            let made = words(&tokens);
            let want = case["words"].as_array().unwrap();
            let name = &case["name"];
            assert_eq!(made.len(), want.len(), "{name}");
            for (got, want) in made.iter().zip(want) {
                assert_eq!(got.text, want["text"].as_str().unwrap(), "{name}");
                let close = |a: f64, b: &Value| (a - b.as_f64().unwrap()).abs() < 1e-4;
                assert!(close(got.start.into(), &want["start"]), "{name}: start");
                assert!(close(got.end.into(), &want["end"]), "{name}: end");
                let confidence = got.rest["confidence"].as_f64().unwrap();
                assert!(close(confidence, &want["confidence"]), "{name}: confidence");
            }
        }
    }

    #[test]
    fn the_shared_sentence_ends_hold() {
        for case in fixture()["sentence_ends"].as_array().unwrap() {
            let word = token(case["text"].as_str().unwrap(), 0.0, 1.0);
            let word = &words(&[word])[0];
            assert_eq!(
                ends_sentence(word),
                case["ends"].as_bool().unwrap(),
                "{}",
                word.text
            );
        }
    }

    #[test]
    fn segments_end_at_sentences_and_the_rest_forms_the_last() {
        let made = words(&[
            token(" Hi.", 0.0, 0.5),
            token(" How", 0.5, 0.9),
            token(" are", 0.8, 1.2),
            token(" you?", 1.2, 1.6),
            token(" Fine", 2.0, 2.4),
        ]);
        let segs = segments(made);
        let texts: Vec<_> = segs.iter().map(|s| s.rest["text"].clone()).collect();
        assert_eq!(texts, ["Hi.", "How are you?", "Fine"]);
        assert_eq!(segs[1].rest["id"], "2");
        assert_eq!(
            (segs[1].rest["start"].as_f64(), segs[1].words[0].end),
            (Some(0.5), 0.8)
        );
    }

    #[test]
    fn the_shared_cases_of_pauses_and_segments_hold() {
        for case in fixture()["pause_segments"].as_array().unwrap() {
            let tokens: Vec<Token> = serde_json::from_value(case["tokens"].clone()).unwrap();
            let made: Vec<_> = segments(words(&tokens))
                .iter()
                .map(|s| s.rest["text"].as_str().unwrap().to_string())
                .collect();
            let want: Vec<_> = case["segments"]
                .as_array()
                .unwrap()
                .iter()
                .map(|s| s.as_str().unwrap())
                .collect();
            assert_eq!(made, want, "{}", case["name"]);
        }
    }

    #[test]
    fn no_words_make_no_segments() {
        assert!(segments(vec![]).is_empty());
        assert!(words(&[token("<blank>", 0.0, 1.0), token(" ", 1.0, 2.0)]).is_empty());
    }
}
