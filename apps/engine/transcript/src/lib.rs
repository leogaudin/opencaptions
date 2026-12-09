//! What a transcript is, and what is done to one without drawing it: the words and segments the
//! apps and the server exchange (the API's `Transcript` schema), how speech pauses and where
//! sentences end, a speech model's pieces made into words (`tokens`), and subtitle files read into
//! words (`subtitles`). The caption engine (`opencaptions-engine`) draws these words; this crate
//! knows nothing of drawing. Both ship in the one library the apps link.
//!
//! A transcript keeps its unknown fields, so an edit hands back everything it was given; its times
//! are f32, the precision the engine draws at.

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

pub mod choice;
pub mod speech;
pub mod subtitles;
pub mod text;
pub mod tokens;

/// The shortest a word is made, in seconds: by retiming it, or where a file gives it no time.
pub const MIN_WORD_S: f32 = 0.05;

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Word {
    pub text: String,
    pub start: f32,
    pub end: f32,
    #[serde(flatten)]
    pub rest: Map<String, Value>,
}

impl Word {
    /// Whether the word is marked to stand out (`"emphasis": true`): it is set larger.
    pub fn emphasized(&self) -> bool {
        self.rest.get("emphasis") == Some(&Value::Bool(true))
    }

    /// Marks it to stand out, or not; unmarked, it carries no `emphasis` field at all, as the
    /// API writes it.
    pub fn set_emphasis(&mut self, on: bool) {
        if on {
            self.rest.insert("emphasis".to_owned(), Value::Bool(true));
        } else {
            self.rest.remove("emphasis");
        }
    }
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Segment {
    pub words: Vec<Word>,
    #[serde(flatten)]
    pub rest: Map<String, Value>,
}

impl Segment {
    /// A new segment of `words` (at least one), named `id`.
    pub fn new(id: String, words: Vec<Word>) -> Segment {
        let mut segment = Segment {
            words,
            rest: Map::from_iter([("id".to_owned(), Value::String(id))]),
        };
        segment.refresh();
        segment
    }

    /// Sets what is worked out from the words (at least one): the span and the text.
    pub fn refresh(&mut self) {
        let (start, end) = (self.words[0].start, self.words[self.words.len() - 1].end);
        let text: Vec<&str> = self.words.iter().map(|w| w.text.as_str()).collect();
        let text = text.join(" ");
        self.rest.insert("start".into(), start.into());
        self.rest.insert("end".into(), end.into());
        self.rest.insert("text".into(), text.into());
    }
}

/// How loud the voice is through the video, measured once from its audio (the engine's `loudness`):
/// `rate` levels a second from the video's start, each a byte (0 silence, 255 its loudest words),
/// as base64.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
pub struct Loudness {
    pub rate: u32,
    pub values: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Transcript {
    pub duration: f32,
    pub segments: Vec<Segment>,
    /// The voice's loudness, for the look that follows it; absent until it is measured.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub loudness: Option<Loudness>,
    #[serde(flatten)]
    pub rest: Map<String, Value>,
}

impl Transcript {
    /// The spoken language, an ISO 639-1 code; empty if the transcript does not say.
    pub fn language(&self) -> &str {
        self.rest
            .get("language")
            .and_then(|l| l.as_str())
            .unwrap_or("")
    }

    /// Every word in reading order, across segments: the sequence captions are cut from.
    pub fn words(&self) -> impl Iterator<Item = &Word> {
        self.segments.iter().flat_map(|s| &s.words)
    }

    /// This transcript with other segments, everything else kept (without copying its own segments).
    pub fn with_segments(&self, segments: Vec<Segment>) -> Transcript {
        Transcript {
            duration: self.duration,
            segments,
            loudness: self.loudness.clone(),
            rest: self.rest.clone(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_word_keeps_the_fields_it_was_saved_with() {
        // A word given a look before word looks were removed keeps the key, and draws as the rest.
        let json = r#"{"text":"a","start":0.0,"end":1.0,"variant":2}"#;
        let word: Word = serde_json::from_str(json).unwrap();
        assert_eq!(serde_json::to_string(&word).unwrap(), json);
    }

    #[test]
    fn a_segment_works_out_its_span_and_text() {
        let word = |text: &str, start: f32, end: f32| Word {
            text: text.into(),
            start,
            end,
            rest: Map::new(),
        };
        let segment = Segment::new(
            "7".into(),
            vec![word("Hi", 0.5, 0.9), word("there.", 1.0, 1.4)],
        );
        assert_eq!(segment.rest["id"], "7");
        let time = |key: &str| segment.rest[key].as_f64().map(|t| t as f32);
        assert_eq!((time("start"), time("end")), (Some(0.5), Some(1.4)));
        assert_eq!(segment.rest["text"], "Hi there.");
    }
}
