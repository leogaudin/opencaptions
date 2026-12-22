//! Which word of a sentence to make stand out, worked out for the user: the one an editor would enlarge.
//! It goes by what can be measured in any language, with no list of words: how long a word is, how rarely
//! this video says it, how loud and how slowly it is said next to the rest of its sentence, whether it is a
//! figure or a name, and whether it ends the sentence, where the point usually is.

use crate::loudness::decode;
use crate::model::{Segment, Transcript, Word};
use opencaptions_transcript::text::is_unspaced;
use std::collections::HashMap;

/// Sentences shorter than this are already short enough to stand out.
const MIN_WORDS: usize = 4;
/// What a word must score: a sentence with no word above it is left alone.
const THRESHOLD: f32 = 1.25;
/// The least time between two marked words, in seconds: when everything stands out, nothing does.
const APART_S: f32 = 1.5;

/// The transcript with at most one more word marked in each sentence. A sentence with a word marked
/// already is the user's, and is left as it is.
pub fn auto(t: &Transcript) -> Transcript {
    let levels = t
        .loudness
        .as_ref()
        .and_then(|l| Some((l.rate as f32, decode(&l.values)?)));
    let mut said: HashMap<String, f32> = HashMap::new();
    for word in t.words() {
        *said.entry(bare(word)).or_default() += 1.0;
    }
    let mut free_from = 0.0;
    let segments = t
        .segments
        .iter()
        .map(|segment| {
            let mut segment = segment.clone();
            if let Some(i) = segment.words.iter().rposition(Word::emphasized) {
                free_from = segment.words[i].end + APART_S;
            } else if let Some(i) = pick(&segment, &said, levels.as_ref())
                && segment.words[i].start >= free_from
            {
                segment.words[i].set_emphasis(true);
                free_from = segment.words[i].end + APART_S;
            }
            segment
        })
        .collect();
    t.with_segments(segments)
}

/// A word's letters and digits, in lower case.
fn bare(word: &Word) -> String {
    let letters = word.text.chars().filter(|c| c.is_alphanumeric());
    letters.flat_map(char::to_lowercase).collect()
}

/// The word of `segment` that stands out the most, if one does enough.
fn pick(
    segment: &Segment,
    said: &HashMap<String, f32>,
    levels: Option<&(f32, Vec<u8>)>,
) -> Option<usize> {
    let words = &segment.words;
    if words.len() < MIN_WORDS {
        return None;
    }
    let keys: Vec<String> = words.iter().map(bare).collect();
    let loud: Vec<f32> = words.iter().map(|w| loudest(w, levels)).collect();
    let mean = loud.iter().sum::<f32>() / loud.len() as f32;
    let spoken: f32 = words.iter().map(|w| w.end - w.start).sum();
    let letters: usize = keys.iter().map(|k| k.chars().count()).sum();
    let pace = spoken / letters.max(1) as f32;

    let score = |i: usize| -> Option<f32> {
        let (word, key) = (&words[i], &keys[i]);
        // A character of a script written without spaces says about what two letters do.
        let weight = if key.chars().any(is_unspaced) { 2 } else { 1 };
        let length = key.chars().count() * weight;
        // A year, a price or a share is a figure; a digit alone is mostly the time or the date.
        let digits = key.chars().filter(char::is_ascii_digit).count();
        let figure = digits > 1 || (digits == 1 && word.text.contains(['%', '$', '€', '£']));
        if !figure && length < 4 {
            return None;
        }
        let mut score = length.min(9) as f32 / 9.0 + 0.6 / said[key];
        if figure {
            score += 1.0;
        } else {
            if length < 5 {
                score -= 0.3;
            }
            if i > 0 && word.text.chars().next().is_some_and(char::is_uppercase) {
                score += 0.25;
            }
        }
        if mean > 0.0 {
            score += 0.8 * (loud[i] / mean - 1.0);
        }
        if pace > 0.0 && !key.is_empty() {
            let slow = (word.end - word.start) / (key.chars().count() as f32 * pace) - 1.0;
            score += 0.3 * slow.clamp(-1.0, 1.0);
        }
        if i == words.len() - 1 {
            score += 0.25;
        }
        Some(score)
    };
    (0..words.len())
        .filter_map(|i| Some((i, score(i)?)))
        // The first of two equals.
        .reduce(|best, next| if next.1 > best.1 { next } else { best })
        .filter(|best| best.1 > THRESHOLD)
        .map(|best| best.0)
}

/// How loud a word gets, 0 to 1; 0 where the loudness is not known.
fn loudest(word: &Word, levels: Option<&(f32, Vec<u8>)>) -> f32 {
    let Some((rate, values)) = levels else {
        return 0.0;
    };
    let from = ((word.start * rate) as usize).min(values.len());
    let to = ((word.end * rate) as usize).clamp(from, values.len());
    f32::from(values[from..to].iter().copied().max().unwrap_or(0)) / 255.0
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// Sentences said at an even pace, 0.3 s a word, with half a second between them.
    fn transcript(sentences: &[&str]) -> Transcript {
        let mut at = 0.0;
        let segments: Vec<_> = sentences
            .iter()
            .enumerate()
            .map(|(id, sentence)| {
                let words: Vec<_> = sentence
                    .split(' ')
                    .map(|text| {
                        at += 0.3;
                        json!({ "text": text, "start": at - 0.3, "end": at })
                    })
                    .collect();
                at += 0.5;
                json!({ "id": id.to_string(), "words": words })
            })
            .collect();
        serde_json::from_value(json!({ "duration": at, "segments": segments })).unwrap()
    }

    fn marked(t: &Transcript) -> Vec<&str> {
        let marked = t.words().filter(|w| w.emphasized());
        marked.map(|w| w.text.as_str()).collect()
    }

    #[test]
    fn the_word_that_carries_the_sentence_is_marked() {
        let t = transcript(&[
            "A third of the world drives on the left, and they are furious.",
            "On one cold day in 1967, a whole country switched sides.",
            "There is no way.",
            "At 5 it was on.",
        ]);
        assert_eq!(
            marked(&auto(&t)),
            ["furious.", "1967,"],
            "a figure, not the hour, and nothing where nothing stands out"
        );
    }

    #[test]
    fn a_word_said_louder_wins() {
        let mut t = transcript(&["They walked along river banks slowly today."]);
        let quiet = marked(&auto(&t)).first().map(|w| (*w).to_owned());
        assert_ne!(quiet.as_deref(), Some("river"));
        let mut values = vec![90u8; 156];
        values[54..72].fill(255); // "river", from 0.9 to 1.2 s
        t.loudness = Some(crate::model::Loudness {
            rate: 60,
            values: crate::loudness::encode(&values),
        });
        assert_eq!(marked(&auto(&t)), ["river"]);
    }

    #[test]
    fn a_sentence_the_user_marked_is_left_and_marking_twice_changes_nothing() {
        let mut t = transcript(&["It moved the whole country overnight."]);
        t.segments[0].words[2].set_emphasis(true);
        assert_eq!(marked(&auto(&t)), ["the"]);
        let once = auto(&transcript(&[
            "Everyone waited, because everyone was terrified.",
        ]));
        assert_eq!(marked(&once), ["terrified."]);
        assert_eq!(marked(&auto(&once)), ["terrified."]);
    }

    #[test]
    fn a_script_without_spaces_has_its_word_too() {
        let t = transcript(&["没有 声音， 你 也能 看懂字幕。"]);
        assert_eq!(marked(&auto(&t)), ["看懂字幕。"]);
    }
}
