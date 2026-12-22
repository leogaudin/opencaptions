//! Where a caption can be cut in a script written without spaces: the phrases of Japanese, Chinese and
//! Thai, a few characters each, which are lit up and laid out as the words of other languages are.
//!
//! The rule and the models are BudouX's (Google, Apache 2.0, `phrases/`, version 0.11.0): each place
//! between two characters is scored by the characters around it. The server cuts with the same version
//! of the BudouX package, held to the same cases (apps/engine/testdata/phrases.json).

use crate::text::{is_unspaced, join, spaced};
use crate::tokens::PAUSE_S;
use crate::{Transcript, Word};
use serde_json::{Map, Value, json};
use std::collections::HashMap;
use std::sync::OnceLock;

/// Weights by feature (a place around the cut, `UW1` to `TW4`) and by the characters there.
type Weights = HashMap<String, HashMap<String, i32>>;

struct Model {
    weights: Weights,
    total: i32,
}

/// The model for a text: by its language where that says the script, else by its letters.
fn model(text: &str, language: &str) -> Option<&'static Model> {
    static MODELS: [OnceLock<Model>; 4] = [const { OnceLock::new() }; 4];
    let has = |range: std::ops::RangeInclusive<char>| text.chars().any(|c| range.contains(&c));
    let traditional = ["zh-Hant", "zh-TW", "zh-HK"]
        .iter()
        .any(|t| language.starts_with(t));
    let (at, json) = if has('\u{0E00}'..='\u{0E7F}') {
        (0, include_str!("phrases/th.json"))
    } else if language == "ja" || has('\u{3041}'..='\u{30FA}') {
        (1, include_str!("phrases/ja.json"))
    } else if !text.chars().any(is_unspaced) {
        return None;
    } else if traditional {
        (2, include_str!("phrases/zh-hant.json"))
    } else {
        (3, include_str!("phrases/zh-hans.json"))
    };
    Some(MODELS[at].get_or_init(|| {
        let weights: Weights = serde_json::from_str(json).expect("the model is valid");
        let total = weights.values().flat_map(HashMap::values).sum();
        Model { weights, total }
    }))
}

/// A mark drawn on the letter before it, which a cut must not part from it.
fn joins(c: char) -> bool {
    matches!(c, '\u{0E31}' | '\u{0E34}'..='\u{0E3A}' | '\u{0E47}'..='\u{0E4E}' | '\u{3099}' | '\u{309A}' | '\u{FE00}'..='\u{FE0F}' | '\u{200D}')
}

/// Where the phrases of `run` (text with no spaces) begin, as character positions, the first left out.
/// `whole` is the text the run is from, which says the language better than a few letters do.
pub fn cuts(run: &str, whole: &str, language: &str) -> Vec<usize> {
    let chars: Vec<char> = run.chars().collect();
    let Some(model) = model(whole, language) else {
        return vec![];
    };
    let weight = |feature: &str, from: usize, len: usize| -> i32 {
        let Some(chars) = chars.get(from..from + len) else {
            return 0;
        };
        let key: String = chars.iter().collect();
        let weights = model.weights.get(feature);
        weights.and_then(|w| w.get(&key)).copied().unwrap_or(0)
    };
    // Some features begin before the text does.
    let before = |feature: &str, i: usize, back: usize, len: usize| {
        i.checked_sub(back)
            .map_or(0, |from| weight(feature, from, len))
    };
    (1..chars.len())
        .filter(|&i| {
            // Letters and figures of a spaced script stay together, whatever surrounds them.
            let parted = is_unspaced(chars[i - 1]) || is_unspaced(chars[i]);
            let score = before("UW1", i, 3, 1)
                + before("UW2", i, 2, 1)
                + weight("UW3", i - 1, 1)
                + weight("UW4", i, 1)
                + weight("UW5", i + 1, 1)
                + weight("UW6", i + 2, 1)
                + before("BW1", i, 2, 2)
                + weight("BW2", i - 1, 2)
                + weight("BW3", i, 2)
                + before("TW1", i, 3, 3)
                + before("TW2", i, 2, 3)
                + weight("TW3", i - 1, 3)
                + weight("TW4", i, 3);
            parted && 2 * score > model.total && !joins(chars[i])
        })
        .collect()
}

/// Words of a script written without spaces made into its phrases, whatever a speech model made of them:
/// one word a character (Whisper), or a sentence in one (a model that only parts words at spaces). Words
/// with no pause between them are read as one run, in which a word's time is shared evenly by its
/// characters; a phrase lasts from its first character to its last. Other scripts' words are kept, and
/// phrases already made stay as they are.
pub fn regroup(words: Vec<Word>, language: &str) -> Vec<Word> {
    let whole = join(words.iter().map(|w| w.text.as_str()));
    let mut out = vec![];
    let mut run: Vec<Word> = vec![];
    for word in words {
        if let Some(last) = run.last()
            && (spaced(&last.text, &word.text) || word.start - last.end >= PAUSE_S)
        {
            phrases_of(std::mem::take(&mut run), &whole, language, &mut out);
        }
        run.push(word);
    }
    phrases_of(run, &whole, language, &mut out);
    out
}

fn phrases_of(run: Vec<Word>, whole: &str, language: &str, out: &mut Vec<Word>) {
    let text: String = run.iter().map(|w| w.text.as_str()).collect();
    let mut edges = cuts(&text, whole, language);
    if run.len() < 2 && edges.is_empty() {
        out.extend(run);
        return;
    }
    // Each character with when it is said and how sure the model was of its word.
    let chars: Vec<(char, f32, f32, f64)> = run
        .iter()
        .flat_map(|word| {
            let n = word.text.chars().count() as f32;
            let at = move |i: usize| word.start + (word.end - word.start) * i as f32 / n;
            let sure = word
                .rest
                .get("confidence")
                .and_then(Value::as_f64)
                .unwrap_or(1.0);
            let letters = word.text.chars().enumerate();
            letters.map(move |(i, c)| (c, at(i), at(i + 1), sure))
        })
        .collect();
    edges.insert(0, 0);
    edges.push(chars.len());
    out.extend(edges.windows(2).filter(|e| e[0] < e[1]).map(|edge| {
        let part = &chars[edge[0]..edge[1]];
        let sure = part.iter().map(|c| c.3).sum::<f64>() / part.len() as f64;
        Word {
            text: part.iter().map(|c| c.0).collect(),
            start: part[0].1,
            end: part[part.len() - 1].2,
            rest: Map::from_iter([("confidence".to_owned(), json!(sure))]),
        }
    }));
}

/// The transcript with the words of each segment regrouped (`regroup`), in its own language.
pub fn rephrase(t: &Transcript) -> Transcript {
    let segments = t.segments.iter().map(|segment| {
        let mut segment = segment.clone();
        let before = segment.words.len();
        segment.words = regroup(std::mem::take(&mut segment.words), t.language());
        if segment.words.len() != before {
            segment.refresh();
        }
        segment
    });
    t.with_segments(segments.collect())
}

/// Text as words: at its spaces, and at its phrases where the script has none.
pub fn split(text: &str, language: &str) -> Vec<String> {
    text.split_whitespace()
        .flat_map(|run| {
            let chars: Vec<char> = run.chars().collect();
            let mut edges = cuts(run, text, language);
            edges.insert(0, 0);
            edges.push(chars.len());
            let pieces = edges.windows(2).map(|e| chars[e[0]..e[1]].iter().collect());
            pieces.collect::<Vec<String>>()
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_is_cut_where_the_server_cuts_it() {
        #[derive(serde::Deserialize)]
        struct Case {
            language: String,
            text: String,
            words: Vec<String>,
        }
        let cases: Vec<Case> =
            serde_json::from_str(include_str!("../../testdata/phrases.json")).unwrap();
        for case in cases {
            assert_eq!(
                split(&case.text, &case.language),
                case.words,
                "{}",
                case.language
            );
        }
    }

    #[test]
    fn words_become_the_phrases_the_shared_cases_say() {
        #[derive(serde::Deserialize)]
        struct Case {
            name: String,
            language: String,
            words: Vec<Word>,
            phrases: Vec<Word>,
        }
        let cases: Vec<Case> =
            serde_json::from_str(include_str!("../../testdata/regroup.json")).unwrap();
        for case in cases {
            let made = regroup(case.words, &case.language);
            let texts = |words: &[Word]| words.iter().map(|w| w.text.clone()).collect::<Vec<_>>();
            assert_eq!(texts(&made), texts(&case.phrases), "{}", case.name);
            for (got, want) in made.iter().zip(&case.phrases) {
                assert!(
                    (got.start - want.start).abs() < 1e-4,
                    "{}: {got:?}",
                    case.name
                );
                assert!((got.end - want.end).abs() < 1e-4, "{}: {got:?}", case.name);
            }
            // Phrases stay as they are.
            let again = regroup(made.clone(), &case.language);
            assert_eq!(texts(&again), texts(&made), "{}", case.name);
        }
    }
}
