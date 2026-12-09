//! Ripple: each word, as it is said, drops into the line like a stone into water. A wave runs out
//! from it both ways through the letters, which bob up and down and lean with the slope of the wave
//! like boats, then settle: the line is still and readable between words.

use super::*;

/// How fast the wave runs along the line, in font sizes a second.
const SPEED: f32 = 14.0;
/// The length of one wave, in font sizes.
const WAVELENGTH: f32 = 2.2;
/// How high the letters ride at the word that set the wave off, as a share of the font size.
const HEIGHT: f32 = 0.2;
/// The wave loses half its height every this many seconds.
const HALF_LIFE: f32 = 0.3;
/// It loses height as it runs, too: halved this many font sizes from where it started.
const FALL: f32 = 6.0;
/// How far a letter leans at the steepest of the wave, in radians.
const LEAN: f32 = 0.22;
/// How long after a word starts its wave still moves anything.
pub(in crate::scene) const RIPPLE_S: f32 = 1.5;
/// Words not said yet wait at this opacity.
const WAITING: f32 = 0.55;

/// How far up (negative) and how much a letter centred at (`x`, `y`) leans, from every wave still
/// running: a wave spreads in a circle, so a row below feels it later and less.
fn swell(fx: &Fx, (x, y): (f32, f32)) -> (f32, f32) {
    let fs = fx.fs();
    let (mut rise, mut lean) = (0.0, 0.0);
    for s in fx.started().filter(|s| s.a <= RIPPLE_S) {
        let (dx, dy) = (x - s.cx(), y - s.mid());
        let d = (dx * dx + dy * dy).sqrt() / fs;
        let front = SPEED * s.a;
        if d > front {
            continue;
        }
        let turns = (front - d) / WAVELENGTH;
        // The front comes up gently rather than as a step.
        let onset = (turns * 2.0).min(1.0);
        let h = HEIGHT * exp2(-s.a / HALF_LIFE) / (1.0 + d / FALL) * onset;
        rise -= h * sine(turns) * fs;
        lean -= h / HEIGHT * cosine(turns) * LEAN;
    }
    (rise, lean)
}

pub(in crate::scene) fn ripple(fx: &Fx, canvas: &mut Pixmap) {
    let Some(mut ink) = fx.layer() else { return };
    let shown = fx.shown();
    for w in &fx.words {
        let (c, alpha) = if fx.is_act(w) {
            (fx.s.highlight(w.w.index), 1.0)
        } else if w.a >= 0.0 {
            (fx.ink(), 1.0)
        } else {
            (fx.ink(), WAITING)
        };
        let fill = paint(colour(c, alpha * shown));
        let edge = colour(fx.s.stroke_color, alpha * shown);
        let letters: Vec<&Path> = if w.w.clusters.is_empty() {
            w.w.glyphs.iter().collect()
        } else {
            w.w.clusters.iter().collect()
        };
        for path in letters {
            let b = path.bounds();
            let x = b.left() + b.width() / 2.0;
            let (rise, lean) = swell(fx, (x, w.w.baseline - 0.36 * w.fs));
            let at = about((x, w.w.baseline), (1.0, 1.0), lean, (0.0, rise));
            if fx.s.stroke_width > 0.0 {
                fx.edge(&mut ink, path, edge, fx.s.stroke_width * w.w.size, at);
            }
            fx.fill(&mut ink, path, &fill, at);
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    fx.over(canvas, &ink);
}
