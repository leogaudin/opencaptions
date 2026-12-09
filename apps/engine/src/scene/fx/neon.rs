//! Neon: the line is a sign of glass tubes bent into the letters. Every word's tube is there from
//! the start, dark; as a word is said its tube flickers on, the way a tube does when it strikes,
//! and stays lit in its own colour (the highlight colours in turn, a sign of several gases), its
//! light spilling round it. Once lit it holds still, so the frames between words are kept.

use super::*;

/// How long a tube flickers before it holds, and how long each flicker lasts.
pub(in crate::scene) const NEON_S: f32 = 0.42;
const FLICKER_STEP: f32 = 0.035;
/// The tube's width, as a share of the font size.
const TUBE: f32 = 0.075;
/// How bright a dark tube's glass is, and how bright a tube is in a flicker's off moment.
const DARK: f32 = 0.22;
const OFF: f32 = 0.12;

/// How lit word `n`'s tube is, `a` seconds after it started: off and on at random while it
/// strikes, more on than off as it goes, then on.
fn lit(a: f32, n: usize) -> f32 {
    if a < 0.0 {
        return 0.0;
    }
    if a >= NEON_S {
        return 1.0;
    }
    let step = (a / FLICKER_STEP) as u32;
    let settled = a / NEON_S;
    if hash((n as u32).wrapping_mul(97).wrapping_add(step)) < 0.55 + 0.45 * settled {
        1.0
    } else {
        OFF
    }
}

pub(in crate::scene) fn neon(fx: &Fx, canvas: &mut Pixmap) {
    let (Some(mut glass), Some(mut light), Some(mut core)) = (fx.layer(), fx.layer(), fx.layer())
    else {
        return;
    };
    let shown = fx.shown();
    let at = Transform::identity();
    for w in &fx.words {
        let Some(path) = &w.w.glyphs else { continue };
        let gas = fx.s.highlight(w.w.index);
        let width = TUBE * w.fs;
        // The glass, there whether lit or not: the tube's colour, deep and dim.
        fx.edge(
            &mut glass,
            path,
            colour(mix(gas, BLACK, 0.55), (DARK + 0.5) * shown),
            width * 1.5,
            at,
        );
        let on = lit(w.a, w.w.index);
        if on <= 0.0 {
            continue;
        }
        fx.edge(&mut light, path, colour(gas, on), width * 1.3, at);
        fx.edge(
            &mut core,
            path,
            colour(mix(gas, WHITE, 0.7), on),
            width * 0.5,
            at,
        );
    }
    fx.shadow(canvas, &glass, 1.0);
    fx.over(canvas, &glass);
    // The light is the tubes' own colours, spread at three sizes.
    fx.bloom(
        canvas,
        &light,
        &[(0.05, None, 1.0), (0.18, None, 0.9), (0.5, None, 0.55)],
    );
    fx.over(canvas, &light);
    fx.over(canvas, &core);
}
