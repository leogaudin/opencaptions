//! A look's tile: a sample caption drawn in it, which the editors show for each preset and each
//! choice of a setting. Drawn here, so the web and the app show the same tile, and drawn by the code
//! that draws the preview and the export, so a tile cannot disagree with the result.

use serde::Deserialize;
use serde_json::{Map, Value};
use tiny_skia::{BlendMode, ColorU8, Pixmap, PixmapPaint, Transform};

use crate::model::{Align, Blend, Rgba, SceneInput, Segment, Style, Transcript, Word};
use crate::{FontBook, Renderer, Scene};

/// What a tile is drawn from: a look, and whether its letters are in the sample colours.
#[derive(Deserialize)]
pub struct TileInput {
    pub style: Style,
    /// The letters in the sample colours, vivid and mid-toned, for a tile that shows a blend: white
    /// letters show nothing in Darken or Multiply, and black ones nothing in Lighten or Screen, so a
    /// look's own colours would leave some of those tiles blank.
    #[serde(default)]
    pub sample: bool,
}

/// The sample caption's words.
const WORDS: [&str; 3] = ["Make", "it", "pop"];

/// Sizes are tuned against a tall video frame, so the sample is one (a phone video in miniature),
/// and the tile is the band across its middle, where the caption is: a closer look, at 1.5x.
const FRAME: (u32, u32) = (540, 960);
const TILE: (u32, u32) = (360, 200);
/// Every tile is drawn at one size: applying a preset keeps the user's own, so the tiles compare
/// the looks and not how big each happened to be.
const FONT_SIZE: f32 = 64.0;
/// How long each sample word is spoken, in seconds.
const STEP: f32 = 0.4;
/// The card the editors show a tile on, and the light a look which blends is shown over, from one
/// side of the tile to the other: it shows what the look does to every shade of a video.
const CARD: [u8; 3] = [0x23, 0x27, 0x36];
const LIGHT: [u8; 3] = [0xF2, 0xEE, 0xE6];
/// The sample colours: a warm yellow running to a pink, and a cyan highlight. Each is bright but not
/// white and saturated, so every blend does something visible to it over lights and darks alike.
const SAMPLE_FILL: [Rgba; 2] = [Rgba([0xFF, 0xC8, 0x3D, 255]), Rgba([0xFF, 0x3D, 0x7F, 255])];
const SAMPLE_HIGHLIGHT: Rgba = Rgba([0x2E, 0xC4, 0xFF, 255]);

/// The tile: its width, and its pixels as straight-alpha RGBA. The middle word is being spoken,
/// so the highlight and the animation are in view. A look that blends is laid over a ground from
/// light to the card (and is opaque); any other is clear around the caption.
pub fn tile(book: &FontBook, input: TileInput) -> Result<(u32, Vec<u8>), String> {
    let count = WORDS.len();
    let words = (WORDS.iter().enumerate())
        .map(|(i, text)| Word {
            text: (*text).into(),
            start: i as f32 * STEP,
            end: (i + 1) as f32 * STEP,
            rest: Map::new(),
        })
        .collect();
    let transcript = Transcript {
        duration: count as f32 * STEP,
        segments: vec![Segment::new("sample".into(), words)],
        loudness: None,
        rest: Map::from_iter([("language".into(), Value::from("en"))]),
    };
    let mut style = Style {
        font_size: FONT_SIZE,
        position_x: 0.5,
        position_y: 0.5,
        // A tile shows the look centred in its frame: a block held by its left or right edge would
        // start at the middle of it and run off the side.
        align: match input.style.align {
            Align::Justify => Align::Justify,
            _ => Align::Center,
        },
        words_per_line: count as u32,
        ..input.style
    };
    if input.sample {
        style.text_color = SAMPLE_FILL[0];
        style.fill_colors = SAMPLE_FILL.to_vec();
        style.highlight_colors = vec![SAMPLE_HIGHLIGHT];
    }
    let blend = style.blend;
    let scene = SceneInput {
        transcript,
        style,
        width: FRAME.0,
        height: FRAME.1,
        caption_offset_ms: 0,
        watermark: None,
        fallback_fonts: Vec::new(),
    };
    scene.check()?;
    let mut renderer = Renderer::new(Scene::new(book, scene));
    renderer.render((count / 2) as f32 * STEP + STEP / 2.0);
    let frame = renderer.rgba();
    let (x, y) = ((FRAME.0 - TILE.0) / 2, (FRAME.1 - TILE.1) / 2);
    let row = TILE.0 as usize * 4;
    let mut rgba = Vec::with_capacity(row * TILE.1 as usize);
    for r in y..y + TILE.1 {
        let start = (r * FRAME.0 + x) as usize * 4;
        rgba.extend_from_slice(&frame[start..start + row]);
    }
    if let Some(mode) = paint_mode(blend) {
        rgba = blended(&rgba, mode);
    }
    Ok((TILE.0, rgba))
}

/// What tiny-skia calls each blend: the W3C's modes, as the hosts that lay the captions down use them.
fn paint_mode(blend: Blend) -> Option<BlendMode> {
    Some(match blend {
        Blend::Normal => return None,
        Blend::Multiply => BlendMode::Multiply,
        Blend::Screen => BlendMode::Screen,
        Blend::Overlay => BlendMode::Overlay,
        Blend::Darken => BlendMode::Darken,
        Blend::Lighten => BlendMode::Lighten,
        Blend::ColorDodge => BlendMode::ColorDodge,
        Blend::HardLight => BlendMode::HardLight,
        Blend::Difference => BlendMode::Difference,
        Blend::Exclusion => BlendMode::Exclusion,
    })
}

/// The tile's caption (straight-alpha RGBA) laid with `mode` over a ground from light, on the left,
/// to the card, on the right.
fn blended(caption: &[u8], mode: BlendMode) -> Vec<u8> {
    let (w, h) = TILE;
    let mut ground = Pixmap::new(w, h).expect("a tile has a size");
    for (i, px) in ground.pixels_mut().iter_mut().enumerate() {
        let k = (i as u32 % w) as f32 / (w - 1) as f32;
        let [r, g, b] = [0, 1, 2]
            .map(|c| (LIGHT[c] as f32 + (CARD[c] as f32 - LIGHT[c] as f32) * k).round() as u8);
        *px = ColorU8::from_rgba(r, g, b, 255).premultiply();
    }
    lay(&mut ground, caption, mode);
    ground.take()
}

/// Straight-alpha RGBA `over`, the ground's size, laid over the opaque `ground` with `mode`.
fn lay(ground: &mut Pixmap, over: &[u8], mode: BlendMode) {
    let mut layer = Pixmap::new(ground.width(), ground.height()).expect("the ground has a size");
    for (px, p) in layer.pixels_mut().iter_mut().zip(over.as_chunks::<4>().0) {
        *px = ColorU8::from_rgba(p[0], p[1], p[2], p[3]).premultiply();
    }
    let paint = PixmapPaint {
        blend_mode: mode,
        ..PixmapPaint::default()
    };
    ground.draw_pixmap(0, 0, layer.as_ref(), &paint, Transform::identity(), None);
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn book() -> FontBook<'static> {
        let mut book = FontBook::new();
        book.add(include_bytes!("../fonts/Inter.ttf")).unwrap();
        book
    }

    fn input(patch: Value) -> TileInput {
        let mut style = json!({
            "font": "Inter", "font_size": 48, "text_color": "#FFFFFF",
            "highlight_colors": ["#7C3AED"], "background": "none",
            "background_color": "#000000", "background_opacity": 0.0,
            "position_x": 0.2, "position_y": 0.9, "animation": "word_highlight",
            "words_per_line": 1, "stroke_width": 0, "stroke_color": "#000000",
            "shadow_blur": 0, "shadow_color": "#000000"
        });
        for (k, v) in patch.as_object().unwrap() {
            style[k] = v.clone();
        }
        serde_json::from_value(json!({ "style": style })).unwrap()
    }

    #[test]
    fn a_tile_is_the_sample_on_one_line_centred_whatever_the_place_and_size() {
        let (w, plain) = tile(&book(), input(json!({}))).unwrap();
        assert_eq!((w as usize, plain.len()), (360, 360 * 200 * 4));
        assert!(plain.iter().any(|&b| b != 0), "something is drawn");
        let elsewhere = input(json!({ "position_x": 0.8, "font_size": 120, "align": "left" }));
        assert_eq!(tile(&book(), elsewhere).unwrap().1, plain);
        let corners = [0, 359, 199 * 360, 200 * 360 - 1];
        assert!(
            corners.iter().all(|&i| plain[i * 4 + 3] == 0),
            "clear around it"
        );
    }

    #[test]
    fn a_blending_look_is_shown_over_a_ground_from_light_to_dark() {
        let (_, tile) = tile(&book(), input(json!({ "blend": "difference" }))).unwrap();
        let at = |x: usize, y: usize| &tile[(y * 360 + x) * 4..][..4];
        assert_eq!(at(0, 0), [LIGHT[0], LIGHT[1], LIGHT[2], 255]);
        assert_eq!(at(359, 199), [CARD[0], CARD[1], CARD[2], 255]);
        // White over the light side differs from it by its inverse: darker than any of it where the
        // letters are.
        let darkest = (0..200 * 180)
            .map(|i| at(i % 180, i / 180)[1])
            .min()
            .unwrap();
        assert!(darkest < 100, "{darkest}");
    }

    #[test]
    fn in_the_sample_colours_every_blend_shows_white_letters_something() {
        let white = json!({ "text_color": "#FFFFFF", "highlight_colors": ["#FFFFFF"] });
        // What the ground is, with nothing laid over it: a look in Lighten whose letters are black.
        let (_, ground) = tile(
            &book(),
            input(json!({ "blend": "lighten", "text_color": "#000000",
            "highlight_colors": ["#000000"] })),
        )
        .unwrap();
        for blend in [
            "darken",
            "multiply",
            "lighten",
            "screen",
            "color_dodge",
            "overlay",
            "hard_light",
            "difference",
            "exclusion",
        ] {
            let mut look = white.clone();
            look["blend"] = json!(blend);
            let mut sample: TileInput = input(look);
            sample.sample = true;
            let (_, tile) = tile(&book(), sample).unwrap();
            let changed = (tile.iter().zip(&ground))
                .filter(|(a, b)| a.abs_diff(**b) > 24)
                .count();
            assert!(
                changed > 2_000,
                "{blend}: {changed} values differ from the ground"
            );
        }
    }

    #[test]
    fn a_blend_is_what_the_shared_cases_say() {
        let doc: Value = serde_json::from_str(include_str!("../testdata/blends.json")).unwrap();
        for case in doc["cases"].as_array().unwrap() {
            let bytes = |key: &str| -> Vec<u8> {
                let values = case[key].as_array().unwrap();
                values.iter().map(|v| v.as_u64().unwrap() as u8).collect()
            };
            let blend: Blend = serde_json::from_value(case["blend"].clone()).unwrap();
            let (video, caption, expected) = (bytes("video"), bytes("caption"), bytes("expected"));
            let mut ground = Pixmap::new(1, 1).unwrap();
            ground.pixels_mut()[0] =
                ColorU8::from_rgba(video[0], video[1], video[2], 255).premultiply();
            lay(&mut ground, &caption, paint_mode(blend).unwrap());
            let got = &ground.data()[..3];
            let off = (0..3).map(|i| got[i].abs_diff(expected[i])).max().unwrap();
            assert!(off <= 2, "{case}: {got:?}");
        }
    }
}
