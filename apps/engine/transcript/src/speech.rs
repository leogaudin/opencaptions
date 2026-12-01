//! How speech is paced: where the speaker pauses, judged against their own tempo.

use crate::Word;

/// A silence is a pause when it is this many times the usual time from one word's start to the
/// next's. It is judged against how fast the speaker talks, not against a clock: a second of quiet
/// is a pause in a rap and not in a slow documentary.
const PAUSE_PERIODS: f32 = 3.0;

/// Where the speech pauses: the index of every word that comes after one. The usual time between
/// words is the median start-to-start gap, which pauses (being few) do not move. The API holds the
/// same rule, and both are held to `apps/engine/testdata/pauses.json`.
pub fn pauses(words: &[&Word]) -> Vec<usize> {
    let mut periods: Vec<f32> = words
        .windows(2)
        .map(|pair| pair[1].start - pair[0].start)
        .filter(|d| d.is_finite() && *d > 0.0)
        .collect();
    if periods.is_empty() {
        return vec![];
    }
    periods.sort_by(f32::total_cmp);
    let limit = PAUSE_PERIODS * periods[periods.len() / 2];
    (1..words.len())
        .filter(|&i| words[i].start - words[i - 1].end > limit)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{Map, Value};

    fn word(start: f32, end: f32) -> Word {
        Word {
            text: "w".into(),
            start,
            end,
            rest: Map::new(),
        }
    }

    #[test]
    fn the_shared_pause_cases_hold() {
        let cases: Vec<Value> =
            serde_json::from_str(include_str!("../../testdata/pauses.json")).unwrap();
        assert!(cases.len() >= 8);
        for case in cases {
            let words: Vec<Word> = case["words"]
                .as_array()
                .unwrap()
                .iter()
                .map(|w| word(w[0].as_f64().unwrap() as f32, w[1].as_f64().unwrap() as f32))
                .collect();
            let refs: Vec<&Word> = words.iter().collect();
            let expected: Vec<usize> = case["breaks"]
                .as_array()
                .unwrap()
                .iter()
                .map(|i| i.as_u64().unwrap() as usize)
                .collect();
            assert_eq!(pauses(&refs), expected, "{}", case["name"]);
        }
    }
}
