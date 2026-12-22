//! Where a caption can be cut in a script written without spaces: the phrases of Japanese, Chinese and
//! Thai, a few characters each, which are lit up and laid out as the words of other languages are.
//!
//! The rule and the models are BudouX's (Google, Apache 2.0, `phrases/`, version 0.11.0): each place
//! between two characters is scored by the characters around it. The server cuts with the same version
//! of the BudouX package, held to the same cases (apps/engine/testdata/phrases.json).

use crate::text::is_unspaced;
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
}
