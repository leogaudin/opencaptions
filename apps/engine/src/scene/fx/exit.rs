//! Looks about how a word leaves: it is shown while it is said and goes when the next one comes.
//! The last word of a line stays until the line does.

use super::motion::centred;
use super::*;

/// How long a word takes to burn away (Embers) or break apart (Shatter) once the next one starts.
pub(super) const BURN_S: f32 = 0.75;
pub(super) const BREAK_S: f32 = 0.9;
/// How long a spark lives, and over how long after the burn starts they are thrown.
const SPARK_S: f32 = 1.1;
const SPARKS_OVER_S: f32 = 0.7;
const SPARKS: u32 = 30;

/// The next word's time since it started, or None for the last word or before the next starts.
fn next_age(fx: &Fx, w: &Said) -> Option<f32> {
    fx.words.get(w.i + 1).map(|n| n.a).filter(|&a| a >= 0.0)
}

/// Value noise: hashed corners of a grid `cell` pixels wide, blended across each cell.
fn noise(x: f32, y: f32, cell: f32, seed: u32) -> f32 {
    let (gx, gy) = (x / cell, y / cell);
    let (ix, iy) = (gx.floor(), gy.floor());
    let (fx, fy) = (gx - ix, gy - iy);
    let at = |dx: i32, dy: i32| {
        let (cx, cy) = ((ix as i32 + dx) as u32, (iy as i32 + dy) as u32);
        hash(cx.wrapping_mul(7919) ^ cy.wrapping_mul(104_729) ^ seed.wrapping_mul(83_492_791))
    };
    let top = lerp(at(0, 0), at(1, 0), fx);
    let bottom = lerp(at(0, 1), at(1, 1), fx);
    lerp(top, bottom, fy)
}

/// The part of the line's layer a word's slot covers, widened by `pad` pixels, as layer rows and
/// columns (left, top, right, bottom), the last two exclusive.
pub(super) fn slot_in(fx: &Fx, w: &Said, pad: f32, layer: &Pixmap) -> (usize, usize, usize, usize) {
    let (ox, oy) = fx.origin();
    let r = w.w.slot;
    let clampx = |v: f32| (v - ox as f32).clamp(0.0, layer.width() as f32) as usize;
    let clampy = |v: f32| (v - oy as f32).clamp(0.0, layer.height() as f32) as usize;
    (
        clampx((r.left() - pad).floor()),
        clampy((r.top() - pad).floor()),
        clampx((r.right() + pad).ceil()),
        clampy((r.bottom() + pad).ceil()),
    )
}

/// Embers: each word comes in out of a heat haze and burns away when the next one starts, an
/// edge in the highlight colour eating up through the letters while sparks lift off in the glow.
pub(in crate::scene) fn embers(fx: &Fx, canvas: &mut Pixmap) {
    let (Some(mut ink), Some(mut edge), Some(mut sparks)) = (fx.layer(), fx.layer(), fx.layer())
    else {
        return;
    };
    let hot = fx.s.highlight(0);
    let mut haze: Vec<(Pixmap, f32)> = vec![];
    for w in fx.started() {
        let Some(path) = &w.w.glyphs else { continue };
        let burn = next_age(fx, w).map_or(0.0, |a| a / BURN_S);
        if burn >= 1.0 && burn * BURN_S > SPARKS_OVER_S + SPARK_S {
            continue;
        }
        if burn < 1.0 {
            let Some(mut one) = fx.layer() else { continue };
            let came = cubic_out(w.into(0.3));
            fx.fill(
                &mut one,
                path,
                &fx.gradient(w, fx.ink()),
                Transform::identity(),
            );
            if came < 1.0 {
                let mut warm = tint(&one, hot);
                soften(&mut warm, (1.0 - came) * 0.12 * w.fs);
                haze.push((warm, (1.0 - came) * 1.4));
            }
            if burn > 0.0 {
                char_away(fx, w, &mut one, &mut edge, burn, hot);
            }
            onto(&mut ink, &one, came);
        }
        // Sparks thrown from the letters while they burn, rising and swaying as they fade.
        let Some(since) = next_age(fx, w) else {
            continue;
        };
        for n in 0..SPARKS {
            let seed = (w.w.index as u32).wrapping_mul(131) ^ n.wrapping_mul(7_919);
            let age = since - hash(seed) * SPARKS_OVER_S;
            if !(0.0..SPARK_S).contains(&age) {
                continue;
            }
            let x = w.w.ink_x
                + hash(seed ^ 0x51) * w.w.ink_w
                + sine(age * 0.8 + n as f32 * 0.15) * 0.12 * w.fs;
            let y = w.w.baseline
                - (0.2 + 0.6 * hash(seed ^ 0x77)) * w.fs
                - age * (0.85 + 1.05 * hash(seed ^ 0x93)) * w.fs;
            let r = (0.017 + 0.02 * hash(seed ^ 0xb1)) * w.fs;
            if let Some(dot) = PathBuilder::from_circle(x, y, r) {
                fx.fill(
                    &mut sparks,
                    &dot,
                    &paint(colour(hot, 1.0 - age / SPARK_S)),
                    Transform::identity(),
                );
            }
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    for (warm, gain) in &haze {
        fx.put(canvas, warm, *gain, BlendMode::Plus, (0.0, 0.0));
    }
    fx.over(canvas, &ink);
    let glow = fx.s.glow_color;
    fx.bloom(canvas, &edge, &[(0.05, None, 1.1), (0.17, Some(glow), 0.7)]);
    fx.over(canvas, &sparks);
    fx.bloom(canvas, &sparks, &[(0.07, Some(glow), 0.9)]);
}

/// Burns `burn` (0 to 1) of a word away in `one`: what noise and height put past the line is
/// gone, a band at the line glows in `hot` (and is copied to `edge`), and a band below is charred.
fn char_away(fx: &Fx, w: &Said, one: &mut Pixmap, edge: &mut Pixmap, burn: f32, hot: Rgba) {
    let (ox, oy) = fx.origin();
    let (x0, y0, x1, y1) = slot_in(fx, w, 0.1 * w.fs, one);
    let top = w.w.slot.top() - 0.1 * w.fs;
    let tall = w.w.slot.height() + 0.2 * w.fs;
    let line = 1.0 - burn * 1.25;
    let cell = 0.11 * w.fs;
    let stride = one.width() as usize * 4;
    let seed = w.w.index as u32;
    let [hr, hg, hb, _] = hot.0;
    let (one_px, edge_px) = (one.data_mut(), edge.data_mut());
    for y in y0..y1 {
        let fy = (oy + y as i32) as f32;
        let down = ((fy - top) / tall).clamp(0.0, 1.0);
        for x in x0..x1 {
            let j = y * stride + x * 4;
            let a = one_px[j + 3];
            if a == 0 {
                continue;
            }
            let v = noise((ox + x as i32) as f32, fy, cell, seed) * 0.62 + down * 0.38;
            if v > line + 0.05 {
                one_px[j..j + 4].fill(0);
            } else if v > line - 0.02 {
                let a32 = u32::from(a);
                let lit = [hr, hg, hb].map(|c| (u32::from(c) * a32 / 255) as u8);
                one_px[j..j + 3].copy_from_slice(&lit);
                edge_px[j..j + 3].copy_from_slice(&lit);
                edge_px[j + 3] = a;
            } else if v > line - 0.07 {
                for c in &mut one_px[j..j + 3] {
                    *c = (u32::from(*c) * 28 / 100) as u8;
                }
            }
        }
    }
}

/// Shatter: one word at a time in the middle of the caption, punching in with a small kick; when
/// the next word lands the one before cracks into shards that are thrown out and fall.
pub(in crate::scene) fn shatter(fx: &Fx, canvas: &mut Pixmap) {
    let Some(act) = fx.act else { return };
    let Some(mut ink) = fx.layer() else { return };
    let w = &fx.words[act];
    let fill = paint(colour(fx.ink(), 1.0));
    let (moved, centre) = centred(fx, w);
    let mut kick = (0.0, 0.0);
    if w.a < 0.2 {
        let q = w.a / 0.2;
        let frame = (fx.t * 60.0).floor() as u32;
        kick = (
            (hash(frame) - 0.5) * 0.08 * w.fs * (1.0 - q),
            (hash(frame + 7) - 0.5) * 0.06 * w.fs * (1.0 - q),
        );
    }
    let s = lerp(1.35, 1.0, expo_out(w.a / 0.12));
    fx.outlined(
        &mut ink,
        w,
        &fill,
        moved.post_concat(about(centre, (s, s), 0.0, kick)),
    );
    let mut flash = None;
    if let Some(prev) = act.checked_sub(1).map(|i| &fx.words[i])
        && w.a < BREAK_S
    {
        let mut shards = fx.layer();
        if let Some(sh) = shards.as_mut() {
            break_apart(fx, prev, w.a, sh, &fill);
            onto(&mut ink, sh, 1.0);
        }
        if w.a < 0.12 {
            flash = shards.map(|sh| (sh, 0.8 * (1.0 - w.a / 0.12)));
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    fx.over(canvas, &ink);
    if let Some((sh, gain)) = flash {
        fx.bloom(canvas, &sh, &[(0.1, Some(fx.s.glow_color), gain)]);
    }
}

/// Draws word `w` (in the middle of the caption) broken into shards `age` seconds after it broke:
/// a fan of triangles from a point inside it, each thrown outward and up, turning, then falling.
fn break_apart(fx: &Fx, w: &Said, age: f32, px: &mut Pixmap, fill: &Paint) {
    let Some(path) = &w.w.glyphs else { return };
    let (moved, _) = centred(fx, w);
    let b = path.bounds().transform(moved).unwrap_or(path.bounds());
    let pad = 0.05 * w.fs;
    let (l, t, r, bt) = (
        b.left() - pad,
        b.top() - pad,
        b.right() + pad,
        b.bottom() + pad,
    );
    let seed = w.w.index as u32;
    let c = (lerp(l, r, 0.35 + 0.3 * hash(seed ^ 0x11)), (t + bt) / 2.0);
    const N: usize = 11;
    let rim: Vec<(f32, f32)> = (0..N)
        .map(|q| {
            let f = q as f32 / N as f32 * 4.0;
            match f as u32 {
                0 => (lerp(l, r, f), t),
                1 => (r, lerp(t, bt, f - 1.0)),
                2 => (lerp(r, l, f - 2.0), bt),
                _ => (l, lerp(bt, t, f - 3.0)),
            }
        })
        .collect();
    let fade = (1.0 - age / BREAK_S).max(0.0);
    let paint_faded = {
        let mut p = fill.clone();
        p.shader.apply_opacity(fade);
        p
    };
    for q in 0..N {
        let (a, bq) = (rim[q], rim[(q + 1) % N]);
        let g = ((a.0 + bq.0 + c.0) / 3.0, (a.1 + bq.1 + c.1) / 3.0);
        let h = |k: u32| hash(seed.wrapping_mul(31) ^ (q as u32).wrapping_mul(977) ^ k);
        let vx = (g.0 - c.0) * (2.2 + h(1));
        let vy = -(1.0 + 1.33 * h(2)) * w.fs;
        let turn = (h(3) - 0.5) * 6.0 * age;
        let throw = about(
            g,
            (1.0, 1.0),
            turn,
            (vx * age, vy * age + 3.75 * w.fs * age * age),
        );
        let mut pb = PathBuilder::new();
        pb.move_to(c.0, c.1);
        pb.line_to(a.0, a.1);
        pb.line_to(bq.0, bq.1);
        pb.close();
        let Some(tri) = pb.finish() else { continue };
        let Some(mut m) = Mask::new(px.width(), px.height()) else {
            return;
        };
        m.fill_path(&tri, FillRule::Winding, true, fx.local(throw));
        fx.fill_in(px, path, &paint_faded, moved.post_concat(throw), &m);
    }
}
