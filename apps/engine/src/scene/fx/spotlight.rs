//! Spotlight: the line waits in the dark, and a soft pool of stage light glides from word to word
//! as each is said, lighting it up and spilling a little onto the picture behind.

use super::*;

/// How long the light takes to glide from one word to the next.
pub(in crate::scene) const SPOTLIGHT_S: f32 = 0.3;
/// How far towards black the words outside the pool are: in the dark, not see-through, so they
/// read over a bright picture too.
const DIM: f32 = 0.45;
/// The pool's size round the word (font sizes), and how soft its edge is.
const SPILL_X: f32 = 0.45;
const SPILL_Y: f32 = 0.55;
const SOFT: f32 = 0.3;
/// How strongly the light falls on the picture behind the words.
const STAGE: f32 = 0.22;

/// The pool's centre and size, from the word before towards the word being said.
fn pool(fx: &Fx, cur: &Said) -> (f32, f32, f32, f32) {
    let size = |w: &Said| {
        (
            w.w.ink_w + 2.0 * SPILL_X * w.fs,
            (1.0 + 2.0 * SPILL_Y) * w.fs,
        )
    };
    let (cw, ch) = size(cur);
    let Some(prev) = cur.i.checked_sub(1).map(|j| &fx.words[j]) else {
        return (cur.cx(), cur.mid(), cw, ch);
    };
    let k = cubic_in_out(cur.into(SPOTLIGHT_S));
    let (pw, ph) = size(prev);
    (
        lerp(prev.cx(), cur.cx(), k),
        lerp(prev.mid(), cur.mid(), k),
        lerp(pw, cw, k),
        lerp(ph, ch, k),
    )
}

pub(in crate::scene) fn spotlight(fx: &Fx, canvas: &mut Pixmap) {
    let (Some(mut lit), Some(mut dark), Some(mut light)) = (fx.layer(), fx.layer(), fx.layer())
    else {
        return;
    };
    let shown = fx.shown();
    for w in &fx.words {
        let c = if fx.is_act(w) {
            fx.s.highlight(w.w.index)
        } else {
            fx.ink()
        };
        fx.outlined(&mut lit, w, &paint(colour(c, 1.0)), Transform::identity());
        let unlit = paint(colour(mix(fx.ink(), BLACK, DIM), 1.0));
        fx.outlined(&mut dark, w, &unlit, Transform::identity());
    }
    // The light comes up on the first word, and is not there before it.
    let on = fx.act.map(|i| &fx.words[i]).map(|cur| {
        let first = cur.i == 0;
        let up = if first { cubic_out(cur.into(0.2)) } else { 1.0 };
        (pool(fx, cur), up)
    });
    if let Some(((x, y, wd, h), up)) = on
        && let Some(shape) = capsule(x, y, wd, h, h / 2.0)
    {
        fx.fill(
            &mut light,
            &shape,
            &paint(colour(WHITE, up)),
            Transform::identity(),
        );
        soften(&mut light, SOFT * fx.fs());
    }
    fx.shadow(canvas, &lit, 1.0);
    // The pool on the picture, in the glow colour: a stage light, faint.
    fx.put(
        canvas,
        &tint(&light, fx.s.glow_color),
        STAGE * shown,
        BlendMode::Screen,
        (0.0, 0.0),
    );
    // The words in the dark, then lit through the pool.
    fx.put(canvas, &dark, shown, BlendMode::SourceOver, (0.0, 0.0));
    if let (Some(m), Some(mut bright)) = (fx.matte(&light), fx.layer()) {
        bright.draw_pixmap(
            0,
            0,
            lit.as_ref(),
            &PixmapPaint::default(),
            Transform::identity(),
            Some(&m),
        );
        fx.put(canvas, &bright, shown, BlendMode::SourceOver, (0.0, 0.0));
    }
}
