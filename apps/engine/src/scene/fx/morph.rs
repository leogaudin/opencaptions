//! Morph: one line's letters flow into the next's. Each line's ink is turned into a distance field
//! (how far each pixel is from the edge of the letters, less than nothing inside them), the two
//! fields are blended, and the edge of the blend is drawn: shapes that overlap turn into each other,
//! and the ones that do not swell, run together and part like liquid. The fields are measured in
//! whole numbers (a chamfer distance, steps of 3 across and 4 diagonally), so every build draws the
//! same pixels.

use super::*;

/// How long one line takes to turn into the next.
pub(in crate::scene) const MORPH_S: f32 = 0.3;
/// How much the shapes swell halfway through (a share of the font size), which is what makes
/// letters that do not overlap run together instead of fading out and in.
const SWELL: f32 = 0.045;
/// How far round the letters the fields are measured (a share of the font size): past it, a pixel
/// is far from everything.
const REACH: f32 = 0.45;
/// A first line, after a pause, comes in out of a blur over this long.
const ARRIVE_S: f32 = 0.14;

/// Morph: the whole line shows from its start, the word being said in the highlight colour; a line
/// that follows another without a pause turns out of that one's shapes.
pub(in crate::scene) fn morph(fx: &Fx, canvas: &mut Pixmap) {
    let since = fx.t - (fx.line.start - LEAD_S);
    let q = (since / MORPH_S).clamp(0.0, 1.0);
    let Some(mut ink) = fx.layer() else { return };
    match fx.before() {
        Some(prev) if q < 1.0 => {
            let (Some(mut from), Some(mut to)) = (fx.layer(), fx.layer()) else {
                return;
            };
            let white = paint(colour(WHITE, 1.0));
            for w in &prev.words {
                if let Some(path) = &w.glyphs {
                    fx.fill(&mut from, path, &white, Transform::identity());
                }
            }
            for w in &fx.words {
                if let Some(path) = &w.w.glyphs {
                    fx.fill(&mut to, path, &white, Transform::identity());
                }
            }
            blend(fx, &mut ink, &from, &to, cubic_in_out(q));
        }
        _ => {
            for w in &fx.words {
                let c = if fx.is_act(w) {
                    fx.s.highlight(w.w.index)
                } else {
                    fx.ink()
                };
                fx.outlined(&mut ink, w, &paint(colour(c, 1.0)), Transform::identity());
            }
            // A line after a pause has nothing to turn out of: it comes in out of a blur.
            if fx.before().is_none() && since < ARRIVE_S {
                let p = (since / ARRIVE_S).clamp(0.0, 1.0);
                soften(&mut ink, (1.0 - p) * 0.08 * fx.fs());
                let mut shown = ink.clone();
                shown.fill(Color::TRANSPARENT);
                onto(&mut shown, &ink, expo_out(p));
                ink = shown;
            }
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    fx.over(canvas, &ink);
}

/// The shapes in `from` turned `k` of the way into those in `to`, drawn into `ink` in the text
/// colour over the style's outline.
fn blend(fx: &Fx, ink: &mut Pixmap, from: &Pixmap, to: &Pixmap, k: f32) {
    // Only round the letters, as far as the fields reach.
    let (Some(a), Some(b)) = (extent_of(from), extent_of(to)) else {
        return;
    };
    let pad = (REACH * fx.fs()).max(4.0).ceil() as usize + 2;
    let (wd, h) = (ink.width() as usize, ink.height() as usize);
    let x0 = a.0.min(b.0).saturating_sub(pad);
    let y0 = a.1.min(b.1).saturating_sub(pad);
    let x1 = (a.2.max(b.2) + pad).min(wd);
    let y1 = (a.3.max(b.3) + pad).min(h);
    let (rw, rh) = (x1 - x0, y1 - y0);
    let coverage = |px: &Pixmap| -> Vec<u8> {
        let d = px.data();
        (0..rh)
            .flat_map(|y| (0..rw).map(move |x| ((y0 + y) * wd + x0 + x) * 4 + 3))
            .map(|i| d[i])
            .collect()
    };
    let (fa, fb) = (
        signed(&coverage(from), rw, rh),
        signed(&coverage(to), rw, rh),
    );
    let swell = SWELL * fx.fs() * 4.0 * k * (1.0 - k);
    // The outline is stroked on the letters' edge: half of it lies outside.
    let stroke = fx.s.stroke_width / 2.0;
    let (text, edge) = (solid(fx.ink()), solid(fx.s.stroke_color));
    let data = ink.data_mut();
    for y in 0..rh {
        for x in 0..rw {
            let i = y * rw + x;
            let d = lerp(fa[i], fb[i], k) - swell;
            let face = (0.5 - d).clamp(0.0, 1.0);
            let rim = if stroke > 0.0 {
                (0.5 - (d - stroke)).clamp(0.0, 1.0)
            } else {
                0.0
            };
            // The face over its outline, premultiplied.
            let mut px = [0.0f32; 4];
            for (c, (&t, &e)) in px.iter_mut().zip(text.0.iter().zip(edge.0.iter())).take(3) {
                *c = f32::from(t) * face + f32::from(e) * rim * (1.0 - face);
            }
            px[3] = 255.0 * (face + rim * (1.0 - face));
            let o = ((y0 + y) * wd + x0 + x) * 4;
            for (dst, v) in data[o..o + 4].iter_mut().zip(px) {
                *dst = v.round().clamp(0.0, 255.0) as u8;
            }
        }
    }
}

/// A shape's signed distance in pixels from its edge, from its coverage: below nothing inside,
/// above it outside, the edge's own pixels placed by how much of them is covered.
fn signed(cov: &[u8], w: usize, h: usize) -> Vec<f32> {
    let inside: Vec<bool> = cov.iter().map(|&a| a >= 128).collect();
    let to_ink = chamfer(&inside, w, h, true);
    let to_clear = chamfer(&inside, w, h, false);
    cov.iter()
        .enumerate()
        .map(|(i, &a)| {
            if a > 0 && a < 255 {
                0.5 - f32::from(a) / 255.0
            } else if inside[i] {
                0.5 - to_clear[i] as f32 / 3.0
            } else {
                to_ink[i] as f32 / 3.0 - 0.5
            }
        })
        .collect()
}

/// Each pixel's chamfer distance (3 a step across, 4 diagonally) to the nearest pixel that is
/// inside the shape (`to_inside`) or outside it.
fn chamfer(inside: &[bool], w: usize, h: usize, to_inside: bool) -> Vec<u32> {
    const FAR: u32 = u32::MAX / 4;
    let mut d: Vec<u32> = inside
        .iter()
        .map(|&i| if i == to_inside { 0 } else { FAR })
        .collect();
    for y in 0..h {
        for x in 0..w {
            let i = y * w + x;
            let mut v = d[i];
            if x > 0 {
                v = v.min(d[i - 1] + 3);
            }
            if y > 0 {
                v = v.min(d[i - w] + 3);
                if x > 0 {
                    v = v.min(d[i - w - 1] + 4);
                }
                if x + 1 < w {
                    v = v.min(d[i - w + 1] + 4);
                }
            }
            d[i] = v;
        }
    }
    for y in (0..h).rev() {
        for x in (0..w).rev() {
            let i = y * w + x;
            let mut v = d[i];
            if x + 1 < w {
                v = v.min(d[i + 1] + 3);
            }
            if y + 1 < h {
                v = v.min(d[i + w] + 3);
                if x + 1 < w {
                    v = v.min(d[i + w + 1] + 4);
                }
                if x > 0 {
                    v = v.min(d[i + w - 1] + 4);
                }
            }
            d[i] = v;
        }
    }
    d
}
