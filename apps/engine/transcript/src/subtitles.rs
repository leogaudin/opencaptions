//! Subtitle files (SubRip and WebVTT) read into a transcript's words, for captions from
//! subtitles someone already has. Writing them is the engine's: a file's cues are the caption
//! lines it cuts.

use crate::phrases::{cuts, split};
use crate::{MIN_WORD_S, Segment, Transcript, Word};
use serde_json::{Map, json};

/// The transcript with its words replaced by a subtitle file's (SubRip or WebVTT, in UTF-8, UTF-16
/// or Latin-1), for captions from subtitles someone already has. Each cue becomes a segment and its
/// words are timed across it by their length, or from WebVTT's word tags where it has them (as
/// the engine's `subtitles` writes them, so a file it wrote comes back with its timing). The transcript keeps
/// everything else, its duration (the video's length, past which a cue is cut or dropped) included.
pub fn import(t: &Transcript, file: &[u8]) -> Result<Transcript, String> {
    let mut cues = cues(&decode(file));
    cues.sort_by(|a, b| a.start.total_cmp(&b.start));
    let mut segments = vec![];
    let mut end_before = 0.0_f32;
    for cue in cues {
        // Overlapping cues are read one after the other, as captions show them, and each word gets
        // some time even in a cue with none, so no word is lost.
        let start = cue.start.max(end_before);
        if start >= t.duration || cue.words.is_empty() {
            continue;
        }
        let least = start + cue.words.len() as f32 * MIN_WORD_S;
        let end = cue.end.max(least).min(t.duration);
        end_before = end;
        let id = (segments.len() + 1).to_string();
        let words = phrased(cue.words, t.language());
        segments.push(Segment::new(id, timed(words, start, end)));
    }
    if segments.is_empty() {
        return Err("no subtitles within the video".into());
    }
    Ok(t.with_segments(segments))
}

/// The words, those of a script written without spaces parted into phrases; the first keeps the word's start.
fn phrased(words: Vec<(String, Option<f32>)>, language: &str) -> Vec<(String, Option<f32>)> {
    let whole: String = words.iter().map(|w| w.0.as_str()).collect();
    words
        .into_iter()
        .flat_map(|(word, start)| {
            let chars: Vec<char> = word.chars().collect();
            let mut edges = cuts(&word, &whole, language);
            edges.insert(0, 0);
            edges.push(chars.len());
            let part = |e: &[usize]| {
                (
                    chars[e[0]..e[1]].iter().collect(),
                    start.filter(|_| e[0] == 0),
                )
            };
            edges.windows(2).map(part).collect::<Vec<_>>()
        })
        .collect()
}

/// The transcript with each segment said another way: `lines` has the text of each segment in turn
/// (a translation's), in the transcript's language, which the caller has set. Its words are timed across
/// the segment's span by their length. A segment given no words is dropped; everything else stays, the
/// loudness too.
pub fn reword(t: &Transcript, lines: &[String]) -> Result<Transcript, String> {
    if lines.len() != t.segments.len() {
        return Err(format!(
            "{} lines for {} segments",
            lines.len(),
            t.segments.len()
        ));
    }
    let mut segments = vec![];
    for (segment, line) in t.segments.iter().zip(lines) {
        let words: Vec<_> = split(line, t.language())
            .into_iter()
            .map(|w| (w, None))
            .collect();
        let (Some(first), Some(last)) = (segment.words.first(), segment.words.last()) else {
            continue;
        };
        if !words.is_empty() {
            let id = (segments.len() + 1).to_string();
            segments.push(Segment::new(id, timed(words, first.start, last.end)));
        }
    }
    if segments.is_empty() {
        return Err("no words".into());
    }
    Ok(t.with_segments(segments))
}

/// A cue as the file has it: its span, and its words, each with the start a WebVTT tag gives it.
struct Cue {
    start: f32,
    end: f32,
    words: Vec<(String, Option<f32>)>,
}

/// The file's text: UTF-16 by its byte order mark, else UTF-8, else Latin-1 (older SubRip files),
/// whose bytes are each a character.
fn decode(file: &[u8]) -> String {
    let utf16 = |be: bool| {
        let units = file[2..].as_chunks::<2>().0.iter().map(|&b| {
            if be {
                u16::from_be_bytes(b)
            } else {
                u16::from_le_bytes(b)
            }
        });
        char::decode_utf16(units)
            .map(|c| c.unwrap_or(char::REPLACEMENT_CHARACTER))
            .collect()
    };
    match file {
        [0xFF, 0xFE, ..] => utf16(false),
        [0xFE, 0xFF, ..] => utf16(true),
        _ => match std::str::from_utf8(file) {
            Ok(text) => text.trim_start_matches('\u{FEFF}').to_owned(),
            Err(_) => file.iter().map(|&b| char::from(b)).collect(),
        },
    }
}

/// The cues of a SubRip or WebVTT file: each `start --> end` line, and the lines after it up to a
/// blank one as its text. What comes before a cue's times (its number or name, the WebVTT header,
/// notes and styles) never has an arrow in it, and is skipped.
fn cues(text: &str) -> Vec<Cue> {
    let mut cues = vec![];
    let mut lines = text.lines();
    while let Some(line) = lines.next() {
        let Some((start, end)) = line.split_once("-->") else {
            continue;
        };
        let body: Vec<&str> = lines
            .by_ref()
            .map(str::trim)
            .take_while(|l| !l.is_empty())
            .map(dialogue)
            .collect();
        // WebVTT puts the cue's settings after its end.
        let end = end.split_whitespace().next().and_then(seconds);
        if let (Some(start), Some(end)) = (seconds(start), end) {
            cues.push(Cue {
                start,
                end,
                words: words(&body.join(" ")),
            });
        }
    }
    cues
}

/// A line without the dash that starts a speaker's line in a dialogue ("- Hi.").
fn dialogue(line: &str) -> &str {
    match line.strip_prefix('-') {
        Some(rest) if rest.starts_with(char::is_whitespace) => rest.trim_start(),
        _ => line,
    }
}

/// `HH:MM:SS,mmm` (SubRip) or `HH:MM:SS.mmm` and `MM:SS.mmm` (WebVTT), in seconds.
fn seconds(stamp: &str) -> Option<f32> {
    let (clock, fraction) = stamp.trim().rsplit_once(['.', ','])?;
    let parts: Vec<&str> = clock.split(':').collect();
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    if !(2..=3).contains(&parts.len()) || !parts.iter().all(|p| digits(p)) || !digits(fraction) {
        return None;
    }
    let whole = parts
        .iter()
        .fold(0.0, |acc, p| acc * 60.0 + p.parse::<f64>().unwrap_or(0.0));
    let fraction: f64 = format!("0.{fraction}").parse().ok()?;
    Some((whole + fraction) as f32)
}

/// A cue's text as words, without its markup: tags (`<i>`, `<v Speaker>`; a WebVTT time tag gives
/// the next word its start), SubRip's `{\an8}` placements and WebVTT's character references.
fn words(text: &str) -> Vec<(String, Option<f32>)> {
    let mut words = vec![];
    let mut word = String::new();
    let (mut mark, mut start) = (None, None);
    let mut chars = text.chars();
    while let Some(c) = chars.next() {
        match c {
            '<' => {
                let tag: String = chars.by_ref().take_while(|&c| c != '>').collect();
                if let Some(at) = seconds(&tag) {
                    // A time begins a word, in a script with no space before it too.
                    if !word.is_empty() {
                        words.push((references(&std::mem::take(&mut word)), start.take()));
                    }
                    mark = Some(at);
                }
            }
            '{' if chars.as_str().starts_with('\\') => {
                chars.by_ref().take_while(|&c| c != '}').for_each(drop);
            }
            c if c.is_whitespace() => {
                if !word.is_empty() {
                    words.push((references(&std::mem::take(&mut word)), start.take()));
                }
            }
            c => {
                if word.is_empty() {
                    start = mark.take();
                }
                word.push(c);
            }
        }
    }
    if !word.is_empty() {
        words.push((references(&word), start));
    }
    words
}

/// WebVTT's character references as the characters they stand for; a non-breaking space keeps
/// the words on each side together, as one word.
fn references(word: &str) -> String {
    [
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&nbsp;", " "),
        ("&lrm;", "\u{200E}"),
        ("&rlm;", "\u{200F}"),
        ("&amp;", "&"),
    ]
    .iter()
    .fold(word.to_owned(), |w, (name, c)| w.replace(name, c))
}

/// A cue's words timed between `start` and `end`: a word with a start of its own keeps it, and the
/// words between two known starts share the time between them by their length. A word ends where
/// the next begins, the last at the cue's end.
fn timed(words: Vec<(String, Option<f32>)>, start: f32, end: f32) -> Vec<Word> {
    let n = words.len();
    let mut known: Vec<(usize, f32)> = vec![(0, start)];
    known.extend(
        words
            .iter()
            .enumerate()
            .filter_map(|(i, w)| Some((i, w.1?.clamp(start, end)))),
    );
    known.push((n, end));
    // A tag on the first word replaces the cue's start.
    if known[1].0 == 0 {
        known.remove(0);
    }
    let weight = |i: usize| words[i].0.chars().count() as f32;
    let mut starts = Vec::with_capacity(n + 1);
    let mut floor = start;
    for pair in known.windows(2) {
        let ((from, a), (to, b)) = (pair[0], pair[1]);
        // Times never go back, whatever the tags say.
        let a = a.max(floor);
        let b = b.max(a);
        let total: f32 = (from..to).map(weight).sum();
        let mut at = a;
        for i in from..to {
            starts.push(at);
            at += (b - a) * weight(i) / total;
        }
        floor = b;
    }
    starts.push(end);
    words
        .into_iter()
        .enumerate()
        .map(|(i, (text, _))| Word {
            text,
            start: starts[i],
            end: starts[i + 1].max(starts[i]),
            // A file's words are as its author wrote them.
            rest: Map::from_iter([("confidence".to_owned(), json!(1.0))]),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The transcript a video of `duration` seconds starts from, with no words yet.
    fn empty(duration: f32) -> Transcript {
        serde_json::from_value(json!({
            "schema_version": 1, "language": "fr", "language_detection": "manual",
            "duration": duration, "segments": [], "loudness": { "rate": 4, "values": "AAAA" }
        }))
        .unwrap()
    }

    fn timing(t: &Transcript) -> Vec<(String, f32, f32)> {
        t.words()
            .map(|w| (w.text.clone(), w.start, w.end))
            .collect()
    }

    #[test]
    fn a_subrip_cue_is_a_segment_whose_words_share_it_by_length() {
        let srt = "1\n00:00:01,000 --> 00:00:03,000\nHello you\n\n\
                   2\n00:00:04,000 --> 00:00:06,000\n- Bye!\n- Ok go\n";
        let t = import(&empty(10.0), srt.as_bytes()).unwrap();
        assert_eq!(
            timing(&t),
            [
                ("Hello".into(), 1.0, 2.25),
                ("you".into(), 2.25, 3.0),
                ("Bye!".into(), 4.0, 5.0),
                ("Ok".into(), 5.0, 5.5),
                ("go".into(), 5.5, 6.0),
            ]
        );
        assert_eq!(t.segments[1].rest["text"], "Bye! Ok go");
        assert_eq!(
            (
                t.segments[1].rest["id"].as_str(),
                t.segments[1].rest["start"].as_f64()
            ),
            (Some("2"), Some(4.0))
        );
        // Everything but the words is the transcript's own.
        assert_eq!(t.rest["language"], "fr");
        assert_eq!(t.duration, 10.0);
        assert!(t.loudness.is_some());
        assert_eq!(
            t.words().next().unwrap().rest["confidence"],
            1.0,
            "a whole Transcript"
        );
    }

    #[test]
    fn markup_is_read_past() {
        let vtt = "WEBVTT\nKind: captions\n\nNOTE made by hand\n\nintro\n\
                   00:01.000 --> 00:02.000 align:start position:10%\n\
                   {\\an8}<v Ann><i>Fish</i> &amp; chips&nbsp;please &lt;3\n";
        let t = import(&empty(10.0), vtt.as_bytes()).unwrap();
        let texts: Vec<_> = t.words().map(|w| w.text.as_str()).collect();
        assert_eq!(texts, ["Fish", "&", "chips please", "<3"]);
        assert_eq!(t.words().next().unwrap().start, 1.0);
    }

    #[test]
    fn utf16_and_latin1_files_are_read() {
        let srt = "1\r\n00:00:00,000 --> 00:00:01,000\r\nDéjà vu\r\n";
        let mut utf16 = vec![0xFF, 0xFE];
        utf16.extend(srt.encode_utf16().flat_map(u16::to_le_bytes));
        let latin1: Vec<u8> = srt.chars().map(|c| c as u8).collect();
        let bom = [&[0xEF, 0xBB, 0xBF][..], srt.as_bytes()].concat();
        for file in [utf16, latin1, bom] {
            let t = import(&empty(5.0), &file).unwrap();
            assert_eq!(t.words().next().unwrap().text, "Déjà");
        }
    }

    #[test]
    fn cues_are_read_in_order_one_after_the_other_and_within_the_video() {
        let srt = "2\n00:00:02,000 --> 00:00:04,000\nlater\n\n\
                   1\n00:00:01,000 --> 00:00:03,000\nfirst\n\n\
                   3\n00:00:05,000 --> 00:00:09,000\ncut\n\n\
                   4\n00:00:09,000 --> 00:00:10,000\ngone\n";
        let t = import(&empty(6.0), srt.as_bytes()).unwrap();
        assert_eq!(
            timing(&t),
            [
                ("first".into(), 1.0, 3.0),
                ("later".into(), 3.0, 4.0),
                ("cut".into(), 5.0, 6.0)
            ]
        );
    }

    #[test]
    fn a_cue_with_no_time_left_keeps_its_words() {
        // One with no length, and one inside the cue before it.
        let srt = "1\n00:00:01,000 --> 00:00:01,000\none two\n\n\
                   2\n00:00:01,000 --> 00:00:04,000\nthree\n\n\
                   3\n00:00:02,000 --> 00:00:03,000\nfour\n";
        let t = import(&empty(10.0), srt.as_bytes()).unwrap();
        let words: Vec<_> = t.words().collect();
        let texts: Vec<_> = words.iter().map(|w| w.text.as_str()).collect();
        assert_eq!(texts, ["one", "two", "three", "four"]);
        assert!(
            words.iter().all(|w| w.end > w.start),
            "every word has some time"
        );
        assert!(
            words.windows(2).all(|p| p[0].end <= p[1].start + 1e-6),
            "none overlap"
        );
        assert_eq!(words[3].start, 4.0, "the cue inside another comes after it");
    }

    #[test]
    fn a_file_with_no_cues_is_refused() {
        for file in [
            "",
            "WEBVTT\n",
            "just some text\n\nmore",
            "1\n00:00:01,000 --> soon\nhi\n",
        ] {
            assert!(import(&empty(5.0), file.as_bytes()).is_err(), "{file:?}");
        }
        let past = "1\n00:01:00,000 --> 00:01:02,000\nhi\n";
        assert!(
            import(&empty(5.0), past.as_bytes()).is_err(),
            "all after the video"
        );
    }

    #[test]
    fn a_time_begins_a_word_where_the_script_has_no_space() {
        let file = "WEBVTT\n\n00:01.000 --> 00:03.000\n<00:01.000>没有<00:01.500>声音，<00:02.250>看懂。\n";
        let t = import(&empty(10.0), file.as_bytes()).unwrap();
        assert_eq!(
            timing(&t),
            [
                ("没有".into(), 1.0, 1.5),
                ("声音，".into(), 1.5, 2.25),
                ("看懂。".into(), 2.25, 3.0)
            ]
        );
    }

    #[test]
    fn a_translation_takes_each_segment_s_time() {
        let file = "1\n00:00:01,000 --> 00:00:02,000\nHello there.\n\n2\n00:00:04,000 --> 00:00:05,000\nBye.\n";
        let t = import(&empty(10.0), file.as_bytes()).unwrap();
        let lines = |a: &str, b: &str| [a.to_owned(), b.to_owned()];
        let out = reword(&t, &lines("Bon jour.", "Au  revoir ")).unwrap();
        assert_eq!(
            timing(&out),
            [
                ("Bon".into(), 1.0, 1.375),
                ("jour.".into(), 1.375, 2.0),
                ("Au".into(), 4.0, 4.25),
                ("revoir".into(), 4.25, 5.0)
            ]
        );
        assert_eq!(out.loudness, t.loudness, "the voice is the same");
        // A segment with nothing to say goes; a count that does not match is refused.
        assert_eq!(reword(&t, &lines("", "Au")).unwrap().segments.len(), 1);
        assert!(reword(&t, &["Bon".to_owned()]).is_err());
        assert!(reword(&t, &lines("", " ")).is_err());
        // A script without spaces is parted into its phrases.
        let words = reword(&t, &lines("没有声音，你也能看懂。", "再见。")).unwrap();
        assert!(words.segments[0].words.len() > 3 && words.segments[0].words[0].text == "没有");
    }
}
