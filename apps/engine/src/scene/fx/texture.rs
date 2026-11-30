//! Looks with a surface of their own: paint sprayed through a stencil, and a picture that resolves
//! out of blocks.

use super::exit::slot_in;
use super::*;

/// Spray: each word is sprayed on through a stencil, left to right, in the highlight colours in
/// turn, with overspray round the letters; once it is on, paint runs down from it in two drips.
pub(in crate::scene) fn spray(fx: &Fx, canvas: &mut Pixmap) {
    let Some(mut ink) = fx.layer() else { return };
    let frame = (fx.t * 40.0).floor() as u32;
    for w in fx.started() {
        let Some(path) = &w.w.glyphs else { continue };
        let c = fx.s.highlight(w.w.index);
        let Some(mut one) = fx.layer() else { continue };
        fx.fill(
            &mut one,
            path,
            &paint(colour(c, 1.0)),
            Transform::identity(),
        );
        let drips = wet_columns(fx, w, &one);
        overspray(fx, w, &mut one, c);
        let p = cubic_in_out(w.into(0.38));
        if p < 1.0 {
            let (ox, oy) = fx.origin();
            let edge = w.w.ink_x - 0.18 * w.fs + (w.w.ink_w + 0.36 * w.fs) * p;
            let mut pb = PathBuilder::new();
            if let Some(r) =
                Rect::from_ltrb(ox as f32, oy as f32, edge, oy as f32 + one.height() as f32)
            {
                pb.push_rect(r);
            }
            // A ragged front: the spray's edge is a row of soft dabs, never a straight line.
            let (top, tall) = (w.w.slot.top(), w.w.slot.height());
            for q in 0..40u32 {
                let y = top + tall * q as f32 / 40.0;
                let x = edge
                    + (hash(q.wrapping_mul(7) ^ frame.wrapping_mul(2_654_435)) - 0.5) * 0.28 * w.fs;
                pb.push_circle(x, y, 0.115 * w.fs);
            }
            let Some(front) = pb.finish() else { continue };
            let Some(mut m) = Mask::new(one.width(), one.height()) else {
                continue;
            };
            m.fill_path(
                &front,
                FillRule::Winding,
                true,
                fx.local(Transform::identity()),
            );
            ink.draw_pixmap(
                0,
                0,
                one.as_ref(),
                &PixmapPaint::default(),
                Transform::identity(),
                Some(&m),
            );
        } else {
            onto(&mut ink, &one, 1.0);
        }
        let done = ((w.a - 0.35) / 0.9).clamp(0.0, 1.0);
        if done > 0.0 {
            for (q, x) in drips.into_iter().enumerate() {
                let len =
                    (0.23 + 0.33 * hash(w.w.index as u32 * 3 + q as u32)) * w.fs * cubic_out(done);
                let y = w.w.baseline - 0.08 * w.fs;
                let fill = paint(colour(c, 1.0));
                if let Some(run) = capsule(
                    x,
                    y + (len + 0.08 * w.fs) / 2.0,
                    0.064 * w.fs,
                    len + 0.08 * w.fs,
                    0.032 * w.fs,
                ) {
                    fx.fill(&mut ink, &run, &fill, Transform::identity());
                }
                if let Some(bead) = PathBuilder::from_circle(x, y + len + 0.04 * w.fs, 0.05 * w.fs)
                {
                    fx.fill(&mut ink, &bead, &fill, Transform::identity());
                }
            }
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    fx.over(canvas, &ink);
}

/// Where paint can run from a word: two columns (frame x) where its letters are solid at their
/// foot, picked by its index. A drip never starts from a gap between letters.
fn wet_columns(fx: &Fx, w: &Said, one: &Pixmap) -> Vec<f32> {
    let (ox, oy) = fx.origin();
    let y = (w.w.baseline - 3.0).round() as i32 - oy;
    if y < 0 || y >= one.height() as i32 {
        return vec![];
    }
    let row = &one.data()[y as usize * one.width() as usize * 4..][..one.width() as usize * 4];
    let solid =
        |x: i32| x >= 0 && (x as usize) < one.width() as usize && row[x as usize * 4 + 3] > 200;
    let (x0, x1) = (
        (w.w.ink_x.floor() as i32) - ox,
        ((w.w.ink_x + w.w.ink_w).ceil() as i32) - ox,
    );
    let wet: Vec<i32> = (x0..x1)
        .filter(|&x| solid(x - 3) && solid(x) && solid(x + 3))
        .collect();
    if wet.is_empty() {
        return vec![];
    }
    (0..2u32)
        .map(|q| {
            let pick = hash(w.w.index as u32 * 19 + q * 5);
            (wet[((pick * wet.len() as f32) as usize).min(wet.len() - 1)] + ox) as f32
        })
        .collect()
}

/// Specks of paint round a word's letters, thickest at their edge: a blur of the letters decides
/// how likely a pixel just outside them is to have caught some.
fn overspray(fx: &Fx, w: &Said, one: &mut Pixmap, c: Rgba) {
    let sigma = 0.08 * w.fs;
    let Some(extent) = extent_of(one) else { return };
    let Some((mut soft, px0, py0)) = cut_out(one, extent, blur_reach(sigma)) else {
        return;
    };
    soften(&mut soft, sigma);
    let (ox, oy) = fx.origin();
    let (sw, ow) = (soft.width() as usize, one.width() as usize);
    let seed = w.w.index as u32;
    let [r, g, b, _] = c.0;
    let soft_px = soft.data().to_vec();
    let one_px = one.data_mut();
    for y in 0..soft.height() as usize {
        for x in 0..sw {
            let spread = soft_px[(y * sw + x) * 4 + 3];
            if spread == 0 {
                continue;
            }
            let (lx, ly) = (px0 as usize + x, py0 as usize + y);
            let j = (ly * ow + lx) * 4;
            if one_px[j + 3] > 20 {
                continue;
            }
            let (fxp, fyp) = ((ox + lx as i32) as u32, (oy + ly as i32) as u32);
            let h = hash(fxp.wrapping_mul(73_856_093) ^ fyp.wrapping_mul(19_349_663) ^ seed);
            if h < f32::from(spread) / 255.0 * 0.55 {
                let a = 140 + (100.0 * hash(fxp ^ fyp.wrapping_mul(31) ^ seed)) as u32;
                for (k, v) in [r, g, b].into_iter().enumerate() {
                    one_px[j + k] = (u32::from(v) * a / 255) as u8;
                }
                one_px[j + 3] = a as u8;
            }
        }
    }
}

/// The block sizes Resolve steps through, as shares of the font size: big blocks to crisp.
const STEPS: [f32; 6] = [0.55, 0.33, 0.2, 0.12, 0.06, 0.03];

/// Resolve: each word sharpens out of big blocks into crisp letters in a few steps, the blocks in
/// the highlight colour until the word settles to the text colour.
pub(in crate::scene) fn resolve(fx: &Fx, canvas: &mut Pixmap) {
    let (Some(mut ink), Some(mut glow)) = (fx.layer(), fx.layer()) else {
        return;
    };
    for w in fx.started() {
        let Some(path) = &w.w.glyphs else { continue };
        let p = w.into(0.42);
        if p >= 1.0 {
            fx.fill(
                &mut ink,
                path,
                &fx.gradient(w, fx.ink()),
                Transform::identity(),
            );
            continue;
        }
        let Some(mut one) = fx.layer() else { continue };
        let c = fx.s.highlight(w.w.index);
        fx.fill(
            &mut one,
            path,
            &paint(colour(c, 1.0)),
            Transform::identity(),
        );
        let step = STEPS[((p * STEPS.len() as f32) as usize).min(STEPS.len() - 1)];
        mosaic(fx, w, &mut one, (step * w.fs).round().max(1.0) as usize);
        onto(&mut ink, &one, (0.4 + p).min(1.0));
        if fx.is_act(w) {
            onto(&mut glow, &one, 1.0 - p);
        }
    }
    fx.shadow(canvas, &ink, 1.0);
    fx.over(canvas, &ink);
    fx.bloom(canvas, &glow, &[(0.15, None, 0.4)]);
}

/// Each `block` by `block` square round a word (on the frame's grid, so blocks do not swim as the
/// word moves) filled with its average.
fn mosaic(fx: &Fx, w: &Said, px: &mut Pixmap, block: usize) {
    if block <= 1 {
        return;
    }
    let (ox, oy) = fx.origin();
    let (x0, y0, x1, y1) = slot_in(fx, w, 0.3 * w.fs, px);
    let stride = px.width() as usize * 4;
    let snap = |v: usize, o: i32| {
        let f = v as i32 + o;
        (f - f.rem_euclid(block as i32) - o).max(0) as usize
    };
    let data = px.data_mut();
    let mut by = snap(y0, oy);
    while by < y1 {
        let ye = (by + block).min(y1);
        let mut bx = snap(x0, ox);
        while bx < x1 {
            let xe = (bx + block).min(x1);
            let mut sum = [0u32; 4];
            for y in by..ye {
                for x in bx..xe {
                    let j = y * stride + x * 4;
                    for k in 0..4 {
                        sum[k] += u32::from(data[j + k]);
                    }
                }
            }
            let n = ((ye - by) * (xe - bx)) as u32;
            let avg = sum.map(|s| (s / n.max(1)) as u8);
            for y in by..ye {
                for x in bx..xe {
                    let j = y * stride + x * 4;
                    data[j..j + 4].copy_from_slice(&avg);
                }
            }
            bx += block;
        }
        by += block;
    }
}
