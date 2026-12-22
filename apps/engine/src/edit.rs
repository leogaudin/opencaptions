//! Caption edits, shared by every editor: the web through WebAssembly, the phone
//! natively. Captions are the transcript's words in reading order, cut exactly as the scene
//! cuts them (`model::cut`); edits address words by that flat index and rebuild the segments
//! around them. A text edit puts words in the place of words, each with the timing of the one it
//! stands for, so no edit ever has to invent a timing.

use serde::Serialize;

use crate::model::{Segment, Transcript, Word, cut, shifted};

pub use opencaptions_transcript::MIN_WORD_S;

/// One caption as the viewer sees it.
#[derive(Debug, PartialEq, Serialize)]
pub struct Line {
    /// Flat index of the line's first word; the line holds `count` words.
    pub from: usize,
    pub count: usize,
    pub start: f32,
    pub end: f32,
    pub text: String,
}

#[derive(Clone, Copy, Debug)]
pub enum Edge {
    Start,
    End,
}

/// Where a dragged caption block lands on one axis, and the guide line it is on (a share of the axis).
#[derive(Debug, PartialEq)]
pub struct Snap {
    pub position: f32,
    /// The line the block snapped to, or `None` if it is free.
    pub line: Option<f32>,
}

/// Magnetism for dragging the caption block along one axis. The block has three lines of its own, its
/// start, its middle and its end, and the frame has three: a margin in from each side and the centre. Each
/// of the block's lines is pulled to its own line of the frame (start to the near margin, middle to the
/// centre, end to the far margin) when it is within `threshold` of it, so a caption can sit centred, or
/// flush against either margin whatever its width.
///
/// `position` is where the block is held, as a share of the axis, and `anchor` which part of the block that
/// is (0 its start, 0.5 its middle, 1 its end: a block aligned left is held by its start). `extent` is the
/// block's length as a share of the axis, `size` the axis as the editor shows it and `threshold` the pull,
/// both in pixels, so the pull feels the same at any zoom. `margin` is a share of the axis.
pub fn snap_axis(
    position: f32,
    extent: f32,
    anchor: f32,
    size: f32,
    threshold: f32,
    margin: f32,
) -> Snap {
    // Which part of the block (0 start, 0.5 middle, 1 end) goes with which line of the frame.
    let pairs = [(0.0, margin), (0.5, 0.5), (1.0, 1.0 - margin)];
    let mut best: Option<(f32, Snap)> = None;
    for (part, line) in pairs {
        // Where the block must be held for that part to be on the line.
        let held = line - (part - anchor) * extent;
        let pull = (position - held).abs() * size;
        if pull <= threshold && best.as_ref().is_none_or(|(nearest, _)| pull < *nearest) {
            best = Some((
                pull,
                Snap {
                    position: held,
                    line: Some(line),
                },
            ));
        }
    }
    best.map_or(
        Snap {
            position,
            line: None,
        },
        |(_, snap)| snap,
    )
}

/// The captions as shown: times carry the caption offset, as the scene's do.
pub fn lines(t: &Transcript, words_per_line: u32, offset_ms: i32) -> Vec<Line> {
    let words: Vec<_> = t.words().collect();
    let ranges = cut(&words, words_per_line as usize);
    ranges
        .into_iter()
        .map(|range| {
            let chunk = &words[range.clone()];
            Line {
                from: range.start,
                count: chunk.len(),
                start: shifted(chunk[0].start, offset_ms),
                end: shifted(chunk[chunk.len() - 1].end, offset_ms),
                text: join(chunk.iter().copied()),
            }
        })
        .collect()
}

/// Moves one edge of word `index` to `time` as shown (with the caption offset). Past a
/// neighbour that touches it, the neighbour gives way (a rolling edit): its facing edge is
/// pushed along, down to MIN_WORD_S, and never lengthened, so two captions that meet can
/// have the boundary between them dragged either way. Words stay ordered and never
/// overlap, and where there is room the word keeps at least MIN_WORD_S; the neighbour wins
/// over the minimum. The transcript keeps unshifted times, so the edit converts back.
pub fn retime(t: &Transcript, index: usize, edge: Edge, time: f32, offset_ms: i32) -> Transcript {
    let time = time - offset_ms as f32 / 1000.0;
    let mut entries = flatten(t);
    if index >= entries.len() {
        return t.clone();
    }
    match edge {
        Edge::Start => {
            let before = index.checked_sub(1);
            let (prev_start, prev_end) =
                before.map_or((0.0, 0.0), |i| (entries[i].1.start, entries[i].1.end));
            // The previous word may be shortened to the minimum, not below what it already is.
            let floor = (prev_start + MIN_WORD_S).min(prev_end);
            let w = &mut entries[index].1;
            let start = time.clamp(floor, prev_end.max(w.end - MIN_WORD_S));
            w.start = start;
            if let Some(i) = before.filter(|_| start < prev_end) {
                entries[i].1.end = start;
            }
        }
        Edge::End => {
            let after = (index + 1 < entries.len()).then_some(index + 1);
            let (next_start, next_end) = after.map_or((t.duration, t.duration), |i| {
                (entries[i].1.start, entries[i].1.end)
            });
            // The next word may be shortened to the minimum, not below what it already is.
            let ceiling = next_start.max(next_end - MIN_WORD_S);
            let w = &mut entries[index].1;
            let end = time.clamp(next_start.min(w.start + MIN_WORD_S), ceiling);
            w.end = end;
            if let Some(i) = after.filter(|_| end > next_start) {
                entries[i].1.start = end;
            }
        }
    }
    rebuild(t, entries)
}

/// Sets the text of word `index`, keeping its timing and every other field.
/// Empty text removes the word (and a segment left with none). Spaces inside the
/// text stay, collapsed to one: it is still a single word, timed and drawn as one.
pub fn set_word(t: &Transcript, index: usize, text: &str) -> Result<Transcript, String> {
    let mut entries = flatten(t);
    if index >= entries.len() {
        return Err(format!("no word at index {index}"));
    }
    let text = one_word(text);
    if text.is_empty() {
        entries.remove(index);
    } else {
        entries[index].1.text = text;
    }
    Ok(rebuild(t, entries))
}

/// Marks word `index` to stand out (set larger in every look), or clears the mark, keeping
/// everything else.
pub fn emphasize(t: &Transcript, index: usize, on: bool) -> Result<Transcript, String> {
    let mut entries = flatten(t);
    let Some(entry) = entries.get_mut(index) else {
        return Err(format!("no word at index {index}"));
    };
    entry.1.set_emphasis(on);
    Ok(rebuild(t, entries))
}

/// Replaces `count` words from `index` with one word `text`, timed from the first one's start to
/// the last one's end: "fun guys" heard for "fungi" becomes one word spoken across both. The word
/// keeps the first one's fields, and its segment.
pub fn merge_words(
    t: &Transcript,
    index: usize,
    count: usize,
    text: &str,
) -> Result<Transcript, String> {
    let mut entries = flatten(t);
    if count == 0 || index >= entries.len() || count > entries.len() - index {
        return Err(format!("no {count} words from index {index}"));
    }
    let text = one_word(text);
    if text.is_empty() {
        return Err("the merged word needs text".into());
    }
    let end = entries[index + count - 1].1.end;
    entries.drain(index + 1..index + count);
    entries[index].1.text = text;
    entries[index].1.end = end;
    Ok(rebuild(t, entries))
}

/// Every run of the words `find` (one word or several), whatever the punctuation around them and, unless
/// `match_case`, their case, replaced by the words `with`, each standing for a word of the run with its timing, its other
/// fields and the punctuation around it: "jon" for "John" turns "Jon," into "John,". With more words
/// than the run, the last takes the rest as one word, spaces inside, as `set_word` makes it; with fewer,
/// the last spans the rest of the run, as `merge_words` does; with none, the run is removed (a filler
/// word, everywhere). No timing is invented. Returns the transcript and where each run replaced
/// started, by its first word's flat index in `t`, so an editor can show them before replacing.
pub fn replace_words(
    t: &Transcript,
    find: &str,
    with: &str,
    match_case: bool,
) -> Result<(Transcript, Vec<usize>), String> {
    let key = |text: &str| key(text, match_case);
    let find: Vec<String> = find.split_whitespace().map(key).collect();
    if find.is_empty() || find.iter().any(String::is_empty) {
        return Err("nothing to find".into());
    }
    let with: Vec<&str> = with.split_whitespace().collect();
    let entries = flatten(t);
    let mut kept = Vec::with_capacity(entries.len());
    let (mut at, mut i) = (Vec::new(), 0);
    while i < entries.len() {
        let run = entries.get(i..i + find.len()).filter(|run| {
            run.iter()
                .map(|(_, w)| key(&w.text))
                .eq(find.iter().cloned())
        });
        match run {
            Some(run) => {
                kept.extend(standing_for(run, &with));
                at.push(i);
                i += run.len();
            }
            None => {
                kept.push(entries[i].clone());
                i += 1;
            }
        }
    }
    Ok((rebuild(t, kept), at))
}

/// A word as `replace_words` finds it: without the punctuation around it ("Jon," is "Jon"; "don't"
/// keeps its apostrophe), and in lower case unless the case must match.
fn key(text: &str, match_case: bool) -> String {
    let core = text.trim_matches(|c: char| !c.is_alphanumeric());
    if match_case {
        core.to_owned()
    } else {
        core.to_lowercase()
    }
}

/// The words `with` standing for the words of `run`: each for one, the last for the rest.
fn standing_for(run: &[(usize, Word)], with: &[&str]) -> Vec<(usize, Word)> {
    let n = with.len().min(run.len());
    (0..n)
        .map(|i| {
            let last = i + 1 == n;
            let span = if last { &run[i..] } else { &run[i..=i] };
            let text = if last {
                with[i..].join(" ")
            } else {
                with[i].to_owned()
            };
            let ((owner, first), (_, end)) = (&span[0], &span[span.len() - 1]);
            let around = |w: &Word| {
                let core = w.text.trim_matches(|c: char| !c.is_alphanumeric());
                let start = w.text.find(core).unwrap_or(0);
                (
                    w.text[..start].to_owned(),
                    w.text[start + core.len()..].to_owned(),
                )
            };
            let mut word = first.clone();
            word.text = format!("{}{text}{}", around(first).0, around(end).1);
            word.end = end.end;
            (*owner, word)
        })
        .collect()
}

/// Text as one word: spaces inside stay, collapsed to one.
fn one_word(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Each word paired with the index of the segment it belongs to.
fn flatten(t: &Transcript) -> Vec<(usize, Word)> {
    t.segments
        .iter()
        .enumerate()
        .flat_map(|(i, s)| s.words.iter().map(move |w| (i, w.clone())))
        .collect()
}

/// Regroups words into their segments, refreshing each segment's span and text; a segment
/// left with no words is dropped. Edits keep the words in reading order, so a segment's
/// words come together.
fn rebuild(t: &Transcript, entries: Vec<(usize, Word)>) -> Transcript {
    let mut segments: Vec<Segment> = vec![];
    let mut owner = None;
    for (i, word) in entries {
        if owner != Some(i) {
            owner = Some(i);
            segments.push(Segment {
                words: vec![],
                rest: t.segments[i].rest.clone(),
            });
        }
        if let Some(segment) = segments.last_mut() {
            segment.words.push(word);
        }
    }
    segments.iter_mut().for_each(Segment::refresh);
    t.with_segments(segments)
}

fn join<'a>(words: impl Iterator<Item = &'a Word>) -> String {
    opencaptions_transcript::text::join(words.map(|w| w.text.as_str()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// [one two] [three. Four]: the first line, a sentence, spans both segments.
    fn transcript() -> Transcript {
        serde_json::from_value(json!({
            "schema_version": 1,
            "language": "en",
            "duration": 4.0,
            "segments": [
                { "id": "a", "start": 0.5, "end": 1.3, "text": "one two", "words": [
                    { "text": "one", "start": 0.5, "end": 0.9, "confidence": 0.9 },
                    { "text": "two", "start": 0.9, "end": 1.3, "confidence": 0.8 }] },
                { "id": "b", "start": 1.3, "end": 3.0, "text": "three. Four", "words": [
                    { "text": "three.", "start": 1.3, "end": 1.7, "confidence": 1 },
                    { "text": "Four", "start": 2.6, "end": 3.0, "confidence": 1 }] }
            ]
        }))
        .unwrap()
    }

    fn words(t: &Transcript) -> Vec<(String, f32, f32)> {
        t.words()
            .map(|w| (w.text.clone(), w.start, w.end))
            .collect()
    }

    #[test]
    fn captions_break_at_a_long_pause_and_otherwise_every_n_words() {
        let t: Transcript = serde_json::from_value(json!({
            "schema_version": 1, "language": "en", "duration": 200.0,
            "segments": [
                { "id": "a", "start": 0.0, "end": 1.0, "text": "one two", "words": [
                    { "text": "one", "start": 0.0, "end": 0.5 },
                    { "text": "two", "start": 0.5, "end": 1.0 }] },
                { "id": "b", "start": 120.0, "end": 121.5, "text": "three four five", "words": [
                    { "text": "three", "start": 120.0, "end": 120.5 },
                    { "text": "four", "start": 120.5, "end": 121.0 },
                    { "text": "five", "start": 121.0, "end": 121.5 }] }
            ]
        }))
        .unwrap();
        let cut: Vec<_> = lines(&t, 3, 0)
            .iter()
            .map(|l| (l.from, l.count, l.text.clone()))
            .collect();
        assert_eq!(
            cut,
            [(0, 2, "one two".into()), (2, 3, "three four five".into())]
        );
        // Without the pause the same words are cut by count alone.
        let counts: Vec<_> = lines(&t, 2, 0).iter().map(|l| (l.from, l.count)).collect();
        assert_eq!(counts, [(0, 2), (2, 2), (4, 1)]);
    }

    #[test]
    fn a_word_edit_keeps_everything_else() {
        let t: Transcript = serde_json::from_value(json!({
            "schema_version": 1, "language": "en", "duration": 4.0, "mystery": 7,
            "segments": [{ "id": "a", "start": 0.0, "end": 1.5, "text": "we grew 40", "words": [
                { "text": "we", "start": 0.0, "end": 0.5, "confidence": 0.9 },
                { "text": "grew", "start": 0.5, "end": 1.0 },
                { "text": "40", "start": 1.0, "end": 1.5, "extra": [1] }] }]
        }))
        .unwrap();
        let edited = set_word(&t, 1, "grow").unwrap();
        let kept = serde_json::to_value(&edited).unwrap();
        assert_eq!(kept["mystery"], 7);
        assert_eq!(kept["segments"][0]["words"][0]["confidence"], json!(0.9));
        assert_eq!(kept["segments"][0]["words"][1]["text"], "grow");
        assert_eq!(kept["segments"][0]["words"][2]["extra"], json!([1]));
        assert!(set_word(&t, 9, "x").is_err());
    }

    #[test]
    fn the_caption_snaps_its_middle_to_the_centre_within_the_threshold() {
        // A 400 px axis, 8 px of pull: 0.02 of it. A block held by its middle, 100 px (0.25) long.
        let near = snap_axis(0.51, 0.25, 0.5, 400.0, 8.0, 0.06);
        assert_eq!(
            near,
            Snap {
                position: 0.5,
                line: Some(0.5)
            }
        );
        let free = snap_axis(0.53, 0.25, 0.5, 400.0, 8.0, 0.06);
        assert_eq!(
            free,
            Snap {
                position: 0.53,
                line: None
            }
        );
        // The threshold is in pixels, so a bigger preview pulls over less of the range.
        assert!(snap_axis(0.51, 0.25, 0.5, 400.0, 8.0, 0.06).line.is_some());
        assert!(snap_axis(0.51, 0.25, 0.5, 2000.0, 8.0, 0.06).line.is_none());
        // Exactly at the threshold still snaps; a zero threshold only snaps on the line.
        assert!(snap_axis(0.52, 0.25, 0.5, 400.0, 8.0, 0.06).line.is_some());
        assert!(snap_axis(0.5, 0.25, 0.5, 400.0, 0.0, 0.06).line.is_some());
        assert!(
            snap_axis(0.5001, 0.25, 0.5, 400.0, 0.0, 0.06)
                .line
                .is_none()
        );
    }

    #[test]
    fn each_end_of_the_block_snaps_to_its_own_margin() {
        // Held by its middle and 0.25 long, its start is on the near margin (0.06) at 0.06 + 0.125 and its
        // end on the far one at 0.94 - 0.125.
        let start = snap_axis(0.19, 0.25, 0.5, 400.0, 8.0, 0.06);
        assert_eq!(start.line, Some(0.06));
        assert!((start.position - 0.185).abs() < 1e-6);
        let end = snap_axis(0.82, 0.25, 0.5, 400.0, 8.0, 0.06);
        assert_eq!(end.line, Some(0.94));
        assert!((end.position - 0.815).abs() < 1e-6);
        // Held by its start (a block aligned left) it is the position itself that goes to the margin, and
        // its middle that goes to the centre: 0.5 - 0.125.
        assert_eq!(snap_axis(0.07, 0.25, 0.0, 400.0, 8.0, 0.06).position, 0.06);
        let middle = snap_axis(0.38, 0.25, 0.0, 400.0, 8.0, 0.06);
        assert_eq!(middle.line, Some(0.5));
        assert!((middle.position - 0.375).abs() < 1e-6);
        // Held by its end: the position is the end, which goes to the far margin.
        assert_eq!(snap_axis(0.93, 0.25, 1.0, 400.0, 8.0, 0.06).position, 0.94);
    }

    #[test]
    fn the_nearest_line_wins_when_two_are_in_reach() {
        // A block 0.8 long, held by its middle: it is centred at 0.5 and has its end on the far margin at
        // 0.54. At 0.525 both are in reach of a 10 px pull on a 400 px axis, and the end (6 px) is nearer
        // than the centre (10 px).
        let near = snap_axis(0.525, 0.8, 0.5, 400.0, 10.0, 0.06);
        assert_eq!(near.line, Some(0.94));
        assert!((near.position - 0.54).abs() < 1e-6);
    }

    #[test]
    fn lines_cut_across_segments_like_the_scene() {
        let ls = lines(&transcript(), 3, 0);
        assert_eq!(
            ls,
            [
                Line {
                    from: 0,
                    count: 3,
                    start: 0.5,
                    end: 1.7,
                    text: "one two three.".into(),
                },
                Line {
                    from: 3,
                    count: 1,
                    start: 2.6,
                    end: 3.0,
                    text: "Four".into(),
                },
            ]
        );
    }

    #[test]
    fn edits_keep_every_field_they_do_not_change() {
        let t = retime(&transcript(), 1, Edge::End, 1.2, 0);
        let v = serde_json::to_value(&t).unwrap();
        assert_eq!(v["schema_version"], 1);
        assert_eq!(v["segments"][0]["id"], "a");
        assert_eq!(v["segments"][0]["words"][0]["confidence"], 0.9f32);
        assert_eq!(v["segments"][0]["end"], 1.2f32);
    }

    #[test]
    fn retime_moves_one_edge_and_a_touching_neighbour_gives_way() {
        let t = transcript();
        assert_eq!(
            words(&retime(&t, 0, Edge::Start, 0.2, 0))[0],
            ("one".into(), 0.2, 0.9)
        );
        // Four is in the way, so it is pushed along, down to its minimum.
        let pushed = words(&retime(&t, 2, Edge::End, 3.5, 0));
        assert_eq!(pushed[2].2, 3.0 - MIN_WORD_S);
        assert_eq!(pushed[3], ("Four".into(), 3.0 - MIN_WORD_S, 3.0));
        // Two starts where one ends: dragging it back shortens one, to its minimum.
        let rolled = words(&retime(&t, 1, Edge::Start, 0.1, 0));
        assert_eq!(rolled[0], ("one".into(), 0.5, 0.5 + MIN_WORD_S));
        assert_eq!(rolled[1].1, 0.5 + MIN_WORD_S);
        // And dragging it on shortens two, leaving the boundary where it was put.
        let on = words(&retime(&t, 1, Edge::Start, 1.0, 0));
        assert_eq!((on[0].2, on[1].1), (0.9, 1.0));
        assert_eq!(
            words(&retime(&t, 3, Edge::End, 9.0, 0))[3].2,
            4.0,
            "stops at the end"
        );
        let short = retime(&t, 1, Edge::End, 0.0, 0);
        assert!(
            (words(&short)[1].2 - (0.9 + MIN_WORD_S)).abs() < 1e-6,
            "keeps a minimum"
        );
    }

    #[test]
    fn retime_leaves_a_neighbour_alone_while_there_is_a_gap_to_move_through() {
        let t = transcript();
        let before = words(&t);
        // Three ends at 1.7 and four starts at 2.6: both can move through the gap.
        let extended = words(&retime(&t, 2, Edge::End, 2.0, 0));
        assert_eq!(extended[2].2, 2.0);
        assert_eq!(extended[3], before[3]);
        let earlier = words(&retime(&t, 3, Edge::Start, 2.0, 0));
        assert_eq!(earlier[3].1, 2.0);
        assert_eq!(earlier[2], before[2]);
    }

    #[test]
    fn a_line_starting_on_a_tiny_word_that_touches_the_last_can_still_be_moved() {
        // A word of no length, right against the one before it: nothing to shrink and nowhere
        // to go, which is how a start edge came to be stuck.
        let t: Transcript = serde_json::from_value(json!({
            "duration": 20.0,
            "segments": [{ "id": "a", "start": 9.0, "end": 10.4, "text": "x oh I", "words": [
                { "text": "x", "start": 9.0, "end": 10.0 },
                { "text": "oh", "start": 10.0, "end": 10.0 },
                { "text": "I", "start": 10.0, "end": 10.4 }] }]
        }))
        .unwrap();
        let moved = words(&retime(&t, 1, Edge::Start, 9.6, 0));
        assert_eq!(moved[1], ("oh".into(), 9.6, 10.0));
        assert_eq!(moved[0].2, 9.6, "the word before gives way");
    }

    #[test]
    fn the_caption_offset_is_shown_in_lines_and_removed_from_edits() {
        let ls = lines(&transcript(), 3, 500);
        assert_eq!((ls[0].start, ls[0].end), (1.0, 2.2));
        assert_eq!(lines(&transcript(), 3, -2000)[0].start, 0.0, "clamped");
        // Dragging word three's end to 2.1 as shown at +500 ms writes 1.6.
        let t = retime(&transcript(), 2, Edge::End, 2.1, 500);
        assert!((words(&t)[2].2 - 1.6).abs() < 1e-5, "unshifted on write");
    }

    #[test]
    fn retime_never_crosses_a_neighbour_even_below_the_minimum() {
        // Words shorter than MIN_WORD_S, back to back.
        let t: Transcript = serde_json::from_value(json!({
            "duration": 1.0,
            "segments": [{ "id": "a", "start": 0.0, "end": 0.06, "text": "a b c", "words": [
                { "text": "a", "start": 0.0, "end": 0.02 },
                { "text": "b", "start": 0.02, "end": 0.04 },
                { "text": "c", "start": 0.04, "end": 0.06 }] }]
        }))
        .unwrap();
        let moved = words(&retime(&t, 1, Edge::Start, 0.0, 0));
        assert_eq!(moved[1].1, 0.02, "start cannot pass the previous end");
        let moved = words(&retime(&t, 1, Edge::End, 0.5, 0));
        assert_eq!(moved[1].2, 0.04, "end cannot pass the next start");
        assert!(moved.windows(2).all(|p| p[0].2 <= p[1].1 + 1e-6));
    }

    #[test]
    fn set_word_renames_one_word_and_keeps_everything_else() {
        let t = set_word(&transcript(), 2, "  tres ").unwrap();
        assert_eq!(words(&t)[2], ("tres".into(), 1.3, 1.7), "timing kept");
        assert_eq!(t.segments[1].rest["text"], "tres Four");
        assert_eq!(
            t.segments[0].rest["text"], "one two",
            "other segments untouched"
        );
        let v = serde_json::to_value(&t).unwrap();
        assert_eq!(v["segments"][0]["words"][0]["confidence"], 0.9f32);
        assert_eq!(v["segments"][1]["id"], "b");
    }

    #[test]
    fn set_word_keeps_spaces_inside_as_one_word_with_its_timing() {
        let t = set_word(&transcript(), 0, "  hello   big world ").unwrap();
        assert_eq!(words(&t).len(), 4, "still four words");
        assert_eq!(words(&t)[0], ("hello big world".into(), 0.5, 0.9));
        assert_eq!(t.segments[0].rest["text"], "hello big world two");
    }

    #[test]
    fn emphasis_marks_one_word_and_clearing_it_leaves_no_field() {
        let on = emphasize(&transcript(), 2, true).unwrap();
        let words: Vec<_> = on.words().collect();
        assert!(words[2].emphasized());
        assert!(!words[1].emphasized());
        assert_eq!(words[2].text, transcript().words().nth(2).unwrap().text);
        let off = emphasize(&on, 2, false).unwrap();
        assert!(!serde_json::to_string(&off).unwrap().contains("emphasis"));
        assert!(emphasize(&on, 9, true).is_err());
    }

    #[test]
    fn set_word_refuses_missing_indexes() {
        assert!(set_word(&transcript(), 4, "x").is_err());
    }

    #[test]
    fn set_word_with_nothing_removes_the_word_and_empty_segments() {
        let t = set_word(&transcript(), 1, "  ").unwrap();
        assert_eq!(words(&t).len(), 3);
        assert_eq!(t.segments[0].rest["text"], "one");
        assert_eq!(t.segments[0].rest["end"], 0.9f32, "span follows the words");
        let gone = (0..4).fold(transcript(), |t, _| set_word(&t, 0, "").unwrap());
        assert!(gone.segments.is_empty());
    }

    #[test]
    fn merge_words_spans_every_word_it_replaces() {
        let t = merge_words(&transcript(), 1, 3, " two  three four ").unwrap();
        assert_eq!(
            words(&t),
            vec![
                ("one".into(), 0.5, 0.9),
                ("two three four".into(), 0.9, 3.0)
            ]
        );
        assert_eq!(t.segments.len(), 1, "a segment left with none is dropped");
        assert_eq!(t.segments[0].rest["end"], 3.0f32, "span follows the words");
        let v = serde_json::to_value(&t).unwrap();
        assert_eq!(
            v["segments"][0]["words"][1]["confidence"], 0.8f32,
            "the first one's fields"
        );
        let one = merge_words(&transcript(), 0, 1, "uno").unwrap();
        assert_eq!(
            words(&one)[0],
            ("uno".into(), 0.5, 0.9),
            "one word is a rename"
        );
    }

    #[test]
    fn replace_words_puts_the_new_words_in_every_place_keeping_timing_and_punctuation() {
        let t = said(&["Jon,", "said", "jon.", "Jonathan", "JON's"]);
        let (out, at) = replace_words(&t, "jon", "John", false).unwrap();
        assert_eq!(at, [0, 2], "whole words only: not Jonathan, not JON's");
        assert_eq!(texts(&out), ["John,", "said", "John.", "Jonathan", "JON's"]);
        assert_eq!(times(&out), times(&t), "each keeps its word's timing");
        assert_eq!(out.segments[0].words[0].rest, t.segments[0].words[0].rest);
    }

    #[test]
    fn replace_words_can_match_the_case_too() {
        let t = said(&["Will", "will", "WILL,"]);
        let (out, at) = replace_words(&t, "Will", "Bill", true).unwrap();
        assert_eq!(
            (texts(&out), at),
            (vec!["Bill".into(), "will".into(), "WILL,".into()], vec![0])
        );
        assert_eq!(
            replace_words(&t, "Will", "Bill", false).unwrap().1,
            [0, 1, 2]
        );
    }

    #[test]
    fn replace_words_matches_runs_and_never_invents_a_timing() {
        let t = said(&["the", "fun", "guys", "grew", "(fun", "guys)"]);
        // Fewer words: the last spans the rest of the run.
        let (merged, at) = replace_words(&t, "fun guys", "fungi", false).unwrap();
        assert_eq!(at, [1, 4], "where each run starts in the words before");
        assert_eq!(texts(&merged), ["the", "fungi", "grew", "(fungi)"]);
        assert_eq!(
            (
                merged.words().nth(1).unwrap().start,
                merged.words().nth(1).unwrap().end
            ),
            (1.0, 3.0)
        );
        // More words: the last takes the rest, as one word.
        let (split, _) = replace_words(&said(&["fungi."]), "fungi", "fun guys", false).unwrap();
        assert_eq!(texts(&split), ["fun guys."]);
        // None: the run is gone, and a segment left empty with it.
        let (gone, at) = replace_words(&said(&["um,", "so", "um"]), "UM", "", false).unwrap();
        assert_eq!((texts(&gone), at.len()), (vec!["so".to_owned()], 2));
    }

    #[test]
    fn replace_words_needs_something_to_find_and_finds_nothing_quietly() {
        assert!(replace_words(&said(&["a"]), " ", "b", false).is_err());
        assert!(
            replace_words(&said(&["a"]), "…", "b", false).is_err(),
            "punctuation alone is no word"
        );
        let (same, at) = replace_words(&said(&["a"]), "b", "c", false).unwrap();
        assert_eq!((texts(&same), at.len()), (vec!["a".to_owned()], 0));
    }

    /// `words`, a second each from 0, in one segment.
    fn said(words: &[&str]) -> Transcript {
        let words: Vec<_> = (words.iter().enumerate())
            .map(|(i, w)| json!({ "text": w, "start": i as f32, "end": i as f32 + 1.0, "confidence": 0.5 }))
            .collect();
        serde_json::from_value(json!({
            "schema_version": 1, "language": "en", "duration": 9.0,
            "segments": [{ "id": "a", "words": words }]
        }))
        .unwrap()
    }

    fn texts(t: &Transcript) -> Vec<String> {
        t.words().map(|w| w.text.clone()).collect()
    }

    fn times(t: &Transcript) -> Vec<(f32, f32)> {
        t.words().map(|w| (w.start, w.end)).collect()
    }

    #[test]
    fn merge_words_refuses_missing_words_and_no_text() {
        assert!(merge_words(&transcript(), 3, 2, "x").is_err());
        assert!(merge_words(&transcript(), 4, 1, "x").is_err());
        assert!(merge_words(&transcript(), 0, 0, "x").is_err());
        assert!(merge_words(&transcript(), 0, 2, " ").is_err());
    }
}
