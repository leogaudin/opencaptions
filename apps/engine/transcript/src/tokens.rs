//! A transducer model's output made into a transcript: Parakeet's SentencePiece pieces, each timed,
//! joined into words, and the words into segments that end at a sentence's end. The phone and the
//! agent run this; the server's `sherpa.py` mirrors it, and both are held to
//! `apps/engine/testdata/token-words.json`.

use serde::Deserialize;
use serde_json::{Map, json};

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
/// after it begins the word. An empty piece and a special one (`<blank>`) are skipped. A word's
/// confidence is the geometric mean of its pieces'.
pub fn words(tokens: &[Token]) -> Vec<Word> {
    struct Open {
        text: String,
        start: f32,
        end: f32,
        log_sum: f64,
        pieces: u32,
    }
    let mut open: Vec<Open> = vec![];
    // Whether the next piece begins a word.
    let mut boundary = true;
    for token in tokens {
        let piece = token.text.replace('▁', " ");
        let text = piece.trim();
        if text.is_empty() || (text.starts_with('<') && text.ends_with('>')) {
            boundary |= piece.starts_with(' ');
            continue;
        }
        let log = f64::from(token.confidence.max(1e-9)).ln();
        match open.last_mut() {
            Some(word) if !boundary && !piece.starts_with(' ') => {
                word.text.push_str(text);
                word.end = token.end;
                word.log_sum += log;
                word.pieces += 1;
            }
            _ => {
                open.push(Open {
                    text: text.to_owned(),
                    start: token.start,
                    end: token.end,
                    log_sum: log,
                    pieces: 1,
                });
                boundary = false;
            }
        }
    }
    let mut words: Vec<Word> = open
        .into_iter()
        .map(|w| {
            let start = w.start.max(0.0);
            let confidence = (w.log_sum / f64::from(w.pieces)).exp().clamp(0.0, 1.0);
            Word {
                text: w.text,
                start,
                end: w.end.max(start),
                rest: Map::from_iter([("confidence".to_owned(), json!(confidence))]),
            }
        })
        .collect();
    separate(&mut words);
    words
}

/// Words made into segments, numbered from 1, each ending at a sentence's end
/// (`text::ends_sentence`), the words after the last one forming the last. Every word first ends
/// no later than the next begins: windows decoded apart can overlap by a piece.
pub fn segments(mut words: Vec<Word>) -> Vec<Segment> {
    separate(&mut words);
    let mut segments = vec![];
    let mut current = vec![];
    for word in words {
        let ends = ends_sentence(&word);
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
    fn no_words_make_no_segments() {
        assert!(segments(vec![]).is_empty());
        assert!(words(&[token("<blank>", 0.0, 1.0), token(" ", 1.0, 2.0)]).is_empty());
    }
}
