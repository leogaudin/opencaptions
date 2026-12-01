//! The render request vocabulary, shared with the API's Pydantic schemas.
//! Unknown style fields are ignored so the API can grow without breaking the
//! engine. A transcript keeps its unknown fields, so an edit hands back everything
//! it was given; its times are f32, the precision the engine draws at.

use serde::de::Error as _;
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{Map, Value};
use std::ops::Range;

/// A straight-alpha colour parsed from `#RRGGBB` or `#RRGGBBAA`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rgba(pub [u8; 4]);

impl Rgba {
    pub fn parse(hex: &str) -> Option<Self> {
        let h = hex.strip_prefix('#')?;
        let byte = |i: usize| u8::from_str_radix(h.get(i..i + 2)?, 16).ok();
        match h.len() {
            6 => Some(Self([byte(0)?, byte(2)?, byte(4)?, 255])),
            8 => Some(Self([byte(0)?, byte(2)?, byte(4)?, byte(6)?])),
            _ => None,
        }
    }
}

impl<'de> Deserialize<'de> for Rgba {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let s = String::deserialize(d)?;
        Self::parse(&s).ok_or_else(|| D::Error::custom(format!("invalid colour {s:?}")))
    }
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Background {
    None,
    /// A rounded rectangle.
    Solid,
    Pill,
    /// A rectangle with sharp corners.
    Square,
}

/// How a caption's rows sit in its block, and where the block is anchored.
#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Align {
    /// Rows are centred on each other, and the block on `position_x`.
    #[default]
    Center,
    /// Rows start at the block's left edge, and `position_x` is where that edge sits.
    Left,
    /// Rows end at the block's right edge, and `position_x` is where that edge sits.
    Right,
    /// A poster: short rows, each scaled up to the widest one's width and stacked tight, the block
    /// centred on `position_x`.
    Justify,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Animation {
    WordHighlight,
    HighlightBox,
    WordPop,
    WordFade,
    /// The highlight colour fills each word from left to right as it is said, and stays.
    WordSweep,
    /// An underline in the highlight colour is drawn under each word as it is said, and stays.
    WordUnderline,
    /// Each word is typed out letter by letter as it is said, with a cursor at the end.
    Typewriter,
    /// Nothing moves: the line is shown as it is, for subtitles.
    None,
    /// Each word jumps up past its size as it is said and leans a little, left and right in turn.
    WordBounce,
    /// The line is dim and soft; the word being said comes into focus, bright and a little larger.
    LyricFocus,
    /// One box that slides from word to word as they are said.
    HighlightSlide,
    /// Words light up as they are said, and a thin bar under the line fills as the line is spoken.
    LineBar,
    /// Every word sits on its own label, tilted left and right in turn; the word being said lifts.
    Stickers,
    /// The word being said is raised out of the page: its face lifts off an extrusion that grows.
    WordPress,
    /// Each word's letters rise into place one after another as it is said.
    LetterRise,
    /// Each word slams in, dropping from 1.7 times its size, and the line jolts as it lands.
    WordSlam,
    /// Each word fades in from a blur; the line pushes slowly toward the viewer and floats, and the
    /// word being said glows brighter.
    Drift,
    /// Each word comes out of a short blur as it is said; nothing moves.
    BlurIn,
    /// Bold letters on a heavy outline and a hard drop; the word being said snaps in with motion blur,
    /// takes the gradient, and a light sweep crosses it with a star where it catches.
    Glint,
    /// The type itself moves: the line waits in a hairline weight, the word being said swells to
    /// black and stretches, then settles to medium, and the line reflows round it.
    Weight,
    /// A glowing stroke writes each letter's outline, then the face fills in over its glow; comets
    /// run round the word being said.
    Saber,
    /// Each word tears in like a broken transmission (split colour channels, sliding bands,
    /// scanlines), then locks clean.
    Signal,
    /// A film title card: wide tracking that slowly pulls in as each word fades out of a blur, a
    /// warm halo and grain in the letters.
    Trailer,
    /// A streaky highlighter swipe draws itself behind the word being said, which turns dark on it.
    Marker,
    /// Each word's letters spin through random characters and lock in one by one, glowing.
    Decode,
    /// Light pours out of the letters from a source that sweeps along the line.
    Rays,
    /// Each word slides in trailed by outlined afterimages in the highlight colours, and its outline
    /// ripples out as it lands.
    Echo,
    /// A rule draws itself under the line and each word rises out of a slot on it.
    Reveal,
    /// A focus pull: the line out of focus, focus racking onto each word as it is said while the
    /// camera creeps in and drifts.
    Depth,
    /// Molten metal poured into the letters: drops run together as each word fills, then it settles
    /// to polished metal in a dark rim with a rolling highlight.
    Liquid,
    /// One pill travels from word to word, its front edge leaping ahead and its back edge catching
    /// up, so it stretches and snaps into place.
    Elastic,
    /// Each word arrives in two halves from opposite sides, motion-blurred, and they lock with a
    /// flash along the cut.
    Split,
    /// A solid block sweeps across where the word will be and leaves it behind as it pulls away.
    Block,
    /// One word at a time, filling the caption on its own, punching in with motion blur and a kick
    /// of the camera.
    Beat,
    /// A departures board: each letter on a split-flap tile flips through the alphabet and settles.
    Flap,
    /// A number counts up to its value like an odometer as it is said; other words pop in.
    Count,
    /// The line runs as one row that glides so the word being said sits in the middle, underlined.
    Scroll,
    /// One slot in the middle, the words rolling through it as if printed on a drum.
    Reel,
    /// The line waits as outlines; each word fills from the bottom with a moving wave and a bright
    /// water line.
    Fill,
    /// Each word arrives stretched and smeared sideways, then pulls tight with a little overshoot.
    Snap,
    /// The captions hear the voice: the word being said swells with how loudly it is spoken, a
    /// shouted word shakes, and a waveform under the line draws the voice (from `Transcript::loudness`).
    Pulse,
    /// The word being said is cut out of a solid block, so the picture shows through its letters.
    Knockout,
    /// A serif on a glossy floor: words fade up out of a blur over their own reflection.
    Mirror,
    /// Each word unfolds like paper, the bottom half dropping open and the top following over the crease.
    Fold,
    /// Each word burns away into sparks when the next one starts, and comes in out of a heat haze.
    Embers,
    /// One word at a time, punching in; the one before cracks into shards that fall away.
    Shatter,
    /// Each word sprayed on through a stencil, with overspray and drips, in the highlight colours.
    Spray,
    /// Each word sharpens out of big blocks into crisp letters.
    Resolve,
}

impl Animation {
    /// Every animation, in the order the API and the editors list them.
    pub const ALL: [Animation; 48] = [
        Animation::WordHighlight,
        Animation::HighlightBox,
        Animation::WordPop,
        Animation::WordFade,
        Animation::WordSweep,
        Animation::WordUnderline,
        Animation::Typewriter,
        Animation::None,
        Animation::WordBounce,
        Animation::LyricFocus,
        Animation::HighlightSlide,
        Animation::LineBar,
        Animation::Stickers,
        Animation::WordPress,
        Animation::LetterRise,
        Animation::WordSlam,
        Animation::Drift,
        Animation::BlurIn,
        Animation::Glint,
        Animation::Weight,
        Animation::Saber,
        Animation::Signal,
        Animation::Trailer,
        Animation::Marker,
        Animation::Decode,
        Animation::Rays,
        Animation::Echo,
        Animation::Reveal,
        Animation::Depth,
        Animation::Liquid,
        Animation::Elastic,
        Animation::Split,
        Animation::Block,
        Animation::Beat,
        Animation::Flap,
        Animation::Count,
        Animation::Scroll,
        Animation::Reel,
        Animation::Fill,
        Animation::Snap,
        Animation::Pulse,
        Animation::Knockout,
        Animation::Mirror,
        Animation::Fold,
        Animation::Embers,
        Animation::Shatter,
        Animation::Spray,
        Animation::Resolve,
    ];
}

#[derive(Clone, Copy, Debug, Default, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum TextCase {
    #[default]
    None,
    Upper,
}

fn clear() -> Rgba {
    Rgba([0, 0, 0, 0])
}

fn one() -> f32 {
    1.0
}

fn white() -> Rgba {
    Rgba([255, 255, 255, 255])
}

impl Style {
    /// The first highlight colour, what a single shape is painted in.
    pub fn primary(&self) -> Rgba {
        self.highlight_colors.first().copied().unwrap_or_else(white)
    }

    /// The colour the `index`th word of the transcript is marked in: the highlight colours in turn.
    pub fn highlight(&self, index: usize) -> Rgba {
        self.highlight_colors
            .get(index % self.highlight_colors.len().max(1))
            .copied()
            .unwrap_or_else(white)
    }
}

#[derive(Clone, Debug, Deserialize)]
pub struct Style {
    pub font: String,
    pub font_size: f32,
    pub text_color: Rgba,
    /// What the animation paints in: the first is the primary. A look that marks each word (the lit
    /// word, a box, a label, an underline) takes them in turn, word by word; a single shape (the
    /// sliding box, the bar) is the primary; a sweep runs through all of them across the line.
    pub highlight_colors: Vec<Rgba>,
    pub background: Background,
    pub background_color: Rgba,
    pub background_opacity: f32,
    /// Normalised centre of the caption block, 0..1 across the frame.
    pub position_x: f32,
    pub position_y: f32,
    pub animation: Animation,
    pub words_per_line: u32,
    #[serde(default)]
    pub word_spacing: f32,
    pub stroke_width: f32,
    pub stroke_color: Rgba,
    pub shadow_blur: f32,
    pub shadow_color: Rgba,
    /// Where the shadow falls, away from the letters, tuned like the blur. A shadow with no blur is
    /// solid and is drawn as an extrusion: the outline carried on out to the offset.
    #[serde(default)]
    pub shadow_offset_x: f32,
    #[serde(default)]
    pub shadow_offset_y: f32,
    /// A halo of `glow_color` around the letters (0 for none), the neon look.
    #[serde(default)]
    pub glow_blur: f32,
    #[serde(default = "white")]
    pub glow_color: Rgba,
    #[serde(default)]
    pub text_case: TextCase,
    /// Letters leaned to the right, drawn from the upright face by shearing it.
    #[serde(default)]
    pub italic: bool,
    /// A vertical gradient over each word's letters, top to baseline; empty is `text_color`.
    #[serde(default)]
    pub fill_colors: Vec<Rgba>,
    /// How much a solid shadow (an extrusion) darkens from the front to the back, 0 to 1.
    #[serde(default)]
    pub extrude_shade: f32,
    /// The colour the back of an extrusion fades to from `shadow_color` at the front; fully
    /// transparent for none (the shading alone).
    #[serde(default = "clear")]
    pub extrude_back: Rgba,
    #[serde(default)]
    pub align: Align,
    /// Extra space after each letter, a share of the font size (negative to tighten).
    #[serde(default)]
    pub letter_spacing: f32,
    /// How much wider (or narrower, below 1) the letters are drawn than the face draws them.
    #[serde(default = "one")]
    pub stretch: f32,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Word {
    pub text: String,
    pub start: f32,
    pub end: f32,
    #[serde(flatten)]
    pub rest: Map<String, Value>,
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

/// How loud the voice is through the video, measured once from its audio (`crate::loudness`):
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
    /// The families the words' scripts need that are not bundled, by the transcript's language
    /// (see `scripts::fallback_families`): the host fetches and registers them.
    pub fn fallback_families(&self) -> Vec<String> {
        let language = self
            .rest
            .get("language")
            .and_then(|l| l.as_str())
            .unwrap_or("");
        crate::scripts::fallback_families(self.words().map(|w| w.text.as_str()), language)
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

/// A silence is a pause when it is this many times the usual time from one word's start to the
/// next's. It is judged against how fast the speaker talks, not against a clock: a second of quiet
/// is a pause in a rap and not in a slow documentary.
const PAUSE_PERIODS: f32 = 3.0;

/// Where the speech pauses: the index of every word that comes after one. The usual time between
/// words is the median start-to-start gap, which pauses (being few) do not move. The API holds the
/// same rule, and both are held to `testdata/pauses.json`.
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
fn ends_clause(word: &Word) -> bool {
    bare(word).ends_with(CLAUSE_ENDS)
}

/// Where a caption must end besides the last word: after a pause, so words said minutes apart
/// never share a caption, and after a sentence that the next word does not carry on in lowercase
/// (a new sentence, a new caption). Sorted indices of the words that start a caption.
fn breaks(words: &[&Word]) -> Vec<usize> {
    let mut at = pauses(words);
    at.extend((1..words.len()).filter(|&i| {
        ends_sentence(words[i - 1]) && !words[i].text.starts_with(char::is_lowercase)
    }));
    at.sort_unstable();
    at.dedup();
    at
}

/// How the words are cut into captions, as ranges of the flat word list. Between two breaks (see
/// `breaks`), the words take as few captions as `per_line` allows, as even as they can be ("two
/// words, two words" rather than "three words, one"), each ending on a clause where one is a word
/// from the even cut. The one rule for the scene, the editors' timeline and subtitle files, so
/// what is drawn and what is listed cannot disagree.
pub fn cut(words: &[&Word], per_line: usize) -> Vec<Range<usize>> {
    let per_line = per_line.max(1);
    let mut lines = vec![];
    let mut from = 0;
    for to in breaks(words).into_iter().chain([words.len()]) {
        let mut left = (to - from).div_ceil(per_line);
        while left > 1 {
            let rest = to - from;
            // Each caption after this one keeps a word, and none takes more than `per_line`.
            let sizes =
                rest.saturating_sub((left - 1) * per_line).max(1)..=per_line.min(rest + 1 - left);
            let even = rest.div_ceil(left);
            let size = [even, even - 1, even + 1]
                .into_iter()
                .find(|s| sizes.contains(s) && ends_clause(words[from + s - 1]))
                .unwrap_or(even);
            lines.push(from..from + size);
            from += size;
            left -= 1;
        }
        if from < to {
            lines.push(from..to);
            from = to;
        }
    }
    lines
}

/// A transcript time as it is shown: moved by the caption offset (positive means
/// later) and never before the start. The one rule for the offset, so the scene,
/// the timeline and an export agree; `duration` is the video's length, not a
/// caption time, and is never shifted.
pub fn shifted(t: f32, offset_ms: i32) -> f32 {
    (t + offset_ms as f32 / 1000.0).max(0.0)
}

/// Everything that decides what a frame looks like.
#[derive(Clone, Debug, Deserialize)]
pub struct SceneInput {
    pub transcript: Transcript,
    pub style: Style,
    pub width: u32,
    pub height: u32,
    /// Global caption timing offset in milliseconds; positive shows captions later.
    #[serde(default)]
    pub caption_offset_ms: i32,
    /// A small mark of this text in the top right corner of every frame (a free tier's), drawn by
    /// the engine so the preview and the export carry the same one. None or empty draws nothing.
    #[serde(default)]
    pub watermark: Option<String>,
    /// Families, already registered with the font book, to draw with where the style's font lacks a
    /// letter (see `scripts::fallback_families`), tried in this order before the bundled faces.
    #[serde(default)]
    pub fallback_fonts: Vec<String>,
}

/// The most pixels a frame may have (8K UHD): a frame is held several times over while it
/// is drawn, so an unbounded size is an unbounded allocation.
pub const MAX_FRAME_PIXELS: u64 = 7680 * 4320;
/// The longest transcript a scene accepts, in seconds.
pub const MAX_DURATION_S: f32 = 24.0 * 3600.0;

impl SceneInput {
    /// Whether this input can be drawn. The one place the bounds are written, for the render
    /// server, the browser build and the phone alike: a number that is not finite, or a size
    /// of zero, would otherwise reach the drawing code as a panic, not as a refusal.
    pub fn check(&self) -> Result<(), String> {
        let (w, h) = (self.width, self.height);
        if !(2..=7680).contains(&w) || !(2..=7680).contains(&h) {
            return Err("width and height must be between 2 and 7680".into());
        }
        if u64::from(w) * u64::from(h) > MAX_FRAME_PIXELS {
            return Err(format!(
                "a frame may have at most {MAX_FRAME_PIXELS} pixels"
            ));
        }
        let d = self.transcript.duration;
        if !d.is_finite() || !(0.0..=MAX_DURATION_S).contains(&d) {
            return Err(format!(
                "duration must be between 0 and {MAX_DURATION_S} seconds"
            ));
        }
        if self
            .transcript
            .words()
            .any(|word| !word.start.is_finite() || !word.end.is_finite())
        {
            return Err("every word needs a finite start and end".into());
        }
        let s = &self.style;
        let within = |name: &str, v: f32, lo: f32, hi: f32| {
            if v.is_finite() && (lo..=hi).contains(&v) {
                Ok(())
            } else {
                Err(format!("{name} must be between {lo} and {hi}"))
            }
        };
        within("font_size", s.font_size, 1.0, 2000.0)?;
        within("word_spacing", s.word_spacing, -1000.0, 1000.0)?;
        within("stroke_width", s.stroke_width, 0.0, 500.0)?;
        within("shadow_blur", s.shadow_blur, 0.0, 500.0)?;
        within("shadow_offset_x", s.shadow_offset_x, -1000.0, 1000.0)?;
        within("shadow_offset_y", s.shadow_offset_y, -1000.0, 1000.0)?;
        within("glow_blur", s.glow_blur, 0.0, 500.0)?;
        within("extrude_shade", s.extrude_shade, 0.0, 1.0)?;
        within("letter_spacing", s.letter_spacing, -0.5, 2.0)?;
        within("stretch", s.stretch, 0.25, 4.0)?;
        if s.fill_colors.len() > 4 {
            return Err("fill_colors holds at most 4 colours".into());
        }
        within("background_opacity", s.background_opacity, 0.0, 1.0)?;
        within("position_x", s.position_x, -1.0, 2.0)?;
        within("position_y", s.position_y, -1.0, 2.0)?;
        if !(1..=100).contains(&s.words_per_line) {
            return Err("words_per_line must be between 1 and 100".into());
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `testdata/animations.json` holds the ids once for every side: the API's schema, the web's and the
    /// iPhone's lists are each tested against it.
    #[test]
    fn the_animations_are_the_shared_list() {
        let shared: Vec<String> =
            serde_json::from_str(include_str!("../testdata/animations.json")).unwrap();
        let ours: Vec<String> = Animation::ALL
            .into_iter()
            .map(|a| serde_json::from_value(serde_json::to_value(a).unwrap()).unwrap())
            .collect();
        assert_eq!(ours, shared);
    }

    #[test]
    fn every_animation_is_in_the_list_once_and_in_order() {
        // An exhaustive match: a new animation does not compile until it is placed here, and
        // then `ALL` must hold it at the same place.
        let place = |a: Animation| match a {
            Animation::WordHighlight => 0,
            Animation::HighlightBox => 1,
            Animation::WordPop => 2,
            Animation::WordFade => 3,
            Animation::WordSweep => 4,
            Animation::WordUnderline => 5,
            Animation::Typewriter => 6,
            Animation::None => 7,
            Animation::WordBounce => 8,
            Animation::LyricFocus => 9,
            Animation::HighlightSlide => 10,
            Animation::LineBar => 11,
            Animation::Stickers => 12,
            Animation::WordPress => 13,
            Animation::LetterRise => 14,
            Animation::WordSlam => 15,
            Animation::Drift => 16,
            Animation::BlurIn => 17,
            Animation::Glint => 18,
            Animation::Weight => 19,
            Animation::Saber => 20,
            Animation::Signal => 21,
            Animation::Trailer => 22,
            Animation::Marker => 23,
            Animation::Decode => 24,
            Animation::Rays => 25,
            Animation::Echo => 26,
            Animation::Reveal => 27,
            Animation::Depth => 28,
            Animation::Liquid => 29,
            Animation::Elastic => 30,
            Animation::Split => 31,
            Animation::Block => 32,
            Animation::Beat => 33,
            Animation::Flap => 34,
            Animation::Count => 35,
            Animation::Scroll => 36,
            Animation::Reel => 37,
            Animation::Fill => 38,
            Animation::Snap => 39,
            Animation::Pulse => 40,
            Animation::Knockout => 41,
            Animation::Mirror => 42,
            Animation::Fold => 43,
            Animation::Embers => 44,
            Animation::Shatter => 45,
            Animation::Spray => 46,
            Animation::Resolve => 47,
        };
        for (i, a) in Animation::ALL.into_iter().enumerate() {
            assert_eq!(place(a), i, "{a:?} is out of place");
            // Each is named by its snake_case name, which is what the API and the editors send.
            let name = serde_json::to_value(a).unwrap();
            assert_eq!(serde_json::from_value::<Animation>(name).unwrap(), a);
        }
    }

    fn word(start: f32, end: f32) -> Word {
        Word {
            text: "w".into(),
            start,
            end,
            rest: Map::new(),
        }
    }

    fn input(patch: serde_json::Value) -> SceneInput {
        let mut value = serde_json::json!({
            "width": 1080, "height": 1920,
            "transcript": { "duration": 5.0, "segments": [
                { "words": [{ "text": "hi", "start": 0.0, "end": 1.0 }] }
            ] },
            "style": {
                "font": "Inter", "font_size": 64, "text_color": "#FFFFFF",
                "highlight_colors": ["#7C3AED"], "background": "none",
                "background_color": "#000000", "background_opacity": 0.0,
                "position_x": 0.5, "position_y": 0.84, "animation": "none",
                "words_per_line": 3, "stroke_width": 0, "stroke_color": "#000000",
                "shadow_blur": 0, "shadow_color": "#000000"
            }
        });
        for (k, v) in patch.as_object().unwrap() {
            if value["style"].get(k).is_some() {
                value["style"][k] = v.clone();
            } else {
                value[k] = v.clone();
            }
        }
        serde_json::from_value(value).unwrap()
    }

    #[test]
    fn a_normal_scene_is_accepted() {
        assert_eq!(input(serde_json::json!({})).check(), Ok(()));
    }

    #[test]
    fn numbers_that_would_panic_the_drawing_are_refused_by_name() {
        for (patch, name) in [
            (serde_json::json!({ "font_size": -3 }), "font_size"),
            (serde_json::json!({ "font_size": 0 }), "font_size"),
            (serde_json::json!({ "stroke_width": 1e30 }), "stroke_width"),
            (serde_json::json!({ "shadow_blur": -1 }), "shadow_blur"),
            (serde_json::json!({ "words_per_line": 0 }), "words_per_line"),
            (
                serde_json::json!({ "background_opacity": 2 }),
                "background_opacity",
            ),
            (serde_json::json!({ "width": 0 }), "width"),
            (serde_json::json!({ "height": 9000 }), "width"),
            (
                serde_json::json!({ "width": 7680, "height": 7680 }),
                "pixels",
            ),
        ] {
            let err = input(patch.clone()).check().unwrap_err();
            assert!(err.contains(name), "{patch}: {err}");
        }
    }

    /// The cases the API's copy of the rule is held to as well.
    #[test]
    fn the_shared_pause_cases_hold() {
        let cases: Vec<Value> =
            serde_json::from_str(include_str!("../testdata/pauses.json")).unwrap();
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

    #[test]
    fn a_word_keeps_the_fields_it_was_saved_with() {
        // A word given a look before word looks were removed keeps the key, and draws as the rest.
        let json = r#"{"text":"a","start":0.0,"end":1.0,"variant":2}"#;
        let word: Word = serde_json::from_str(json).unwrap();
        assert_eq!(serde_json::to_string(&word).unwrap(), json);
    }

    #[test]
    fn a_time_that_is_not_a_number_is_refused() {
        let mut scene = input(serde_json::json!({}));
        scene.transcript.segments[0].words[0].end = f32::NAN;
        assert!(scene.check().unwrap_err().contains("finite"));
        let mut long = input(serde_json::json!({}));
        long.transcript.duration = f32::INFINITY;
        assert!(long.check().unwrap_err().contains("duration"));
    }

    #[test]
    fn captions_are_cut_by_count_and_at_pauses() {
        // A word every half second, then a silence of a minute: 3 per line, then a new line.
        let words: Vec<Word> = [0.0, 0.5, 1.0, 1.5, 61.0, 61.5]
            .iter()
            .map(|s| word(*s, s + 0.4))
            .collect();
        let refs: Vec<&Word> = words.iter().collect();
        // Four words at three a caption are two and two, not three and one.
        assert_eq!(cut(&refs, 3), vec![0..2, 2..4, 4..6]);
        assert_eq!(cut(&refs, 10), vec![0..4, 4..6]);
        assert_eq!(cut(&refs, 0), cut(&refs, 1), "a count of nothing is one");
        assert!(cut(&[], 3).is_empty());
    }

    /// A word every half second, spoken without a pause, cut `per_line` a caption.
    fn said(text: &str, per_line: usize) -> Vec<String> {
        let words: Vec<Word> = text
            .split(' ')
            .enumerate()
            .map(|(i, t)| Word {
                text: t.into(),
                ..word(i as f32 * 0.5, i as f32 * 0.5 + 0.4)
            })
            .collect();
        let refs: Vec<&Word> = words.iter().collect();
        let text = |r: Range<usize>| refs[r].iter().map(|w| w.text.as_str()).collect::<Vec<_>>();
        cut(&refs, per_line)
            .into_iter()
            .map(|r| text(r).join(" "))
            .collect()
    }

    #[test]
    fn a_new_sentence_starts_a_new_caption() {
        assert_eq!(
            said("Okay. A little about me: I grew up in Eugene.", 4),
            ["Okay.", "A little about me:", "I grew up", "in Eugene."]
        );
        assert_eq!(
            said("¿Qué tal? «Bien.» Gracias", 5),
            ["¿Qué tal?", "«Bien.»", "Gracias"]
        );
        assert_eq!(
            said("你好。 我很好！ 谢谢", 5),
            ["你好。", "我很好！", "谢谢"]
        );
    }

    #[test]
    fn a_dot_that_ends_no_sentence_is_read_through() {
        // Dots inside the word, and a sentence carried on in lowercase.
        assert_eq!(said("the U.S. Senate", 5), ["the U.S. Senate"]);
        assert_eq!(
            said("apples, pears, etc. and more", 5),
            ["apples, pears, etc. and more"]
        );
    }

    #[test]
    fn a_caption_ends_on_a_clause_near_the_even_cut() {
        // Six words at four a caption are three and three, moved a word to end on the comma.
        assert_eq!(
            said("Jim, thank you for joining us", 4),
            ["Jim, thank you", "for joining us"]
        );
        assert_eq!(
            said("Well thank you, for joining us", 4),
            ["Well thank you,", "for joining us"]
        );
        assert_eq!(
            said("Well thank you for joining, us", 4),
            ["Well thank you", "for joining, us"],
            "a clause two words from the even cut is not taken"
        );
        assert_eq!(
            said("one two three four", 1),
            ["one", "two", "three", "four"]
        );
    }
}
