use super::*;

/// 0 before the word, eased up to 1 while it is spoken, eased back after.
pub(super) fn pulse(t: f32, w: &Placed, secs: f32, ease: fn(f32) -> f32) -> f32 {
    let at = |edge: f32| ease(ramp(t, edge, secs));
    at(w.start - LEAD_S) - at(w.end + TRAIL_S)
}

/// Which way the word at `index` leans: left, then right, in turn.
pub(super) fn lean(w: &Placed) -> f32 {
    if w.index.is_multiple_of(2) { -1.0 } else { 1.0 }
}

/// How much of the way to a word's start the clock is: 0 before it, 1 from it on, kept after.
pub(super) fn reached(t: f32, w: &Placed, secs: f32) -> f32 {
    ramp(t, w.start - LEAD_S, secs)
}

pub(super) fn word_state(anim: Animation, w: &Placed, t: f32) -> WordState {
    let on = pulse(t, w, COLOUR_S, linear);
    let steady = WordState::STEADY;
    match anim {
        Animation::None | Animation::HighlightSlide => steady,
        Animation::WordHighlight => WordState { on, ..steady },
        Animation::HighlightBox => {
            // Grows in with the spring as the word starts, and fades out in place.
            let grow = overshoot(ramp(t, w.start - LEAD_S, BOX_S));
            WordState {
                on,
                box_scale: lerp(BOX_FROM, 1.0, grow),
                ..steady
            }
        }
        Animation::WordPop => WordState {
            on,
            scale: 1.0 + POP * pulse(t, w, MOTION_S, overshoot),
            ..steady
        },
        Animation::WordFade => {
            let at = |edge: f32| ramp(t, edge, MOTION_S);
            let opacity = 0.4 + 0.6 * at(w.start - LEAD_S) - 0.3 * at(w.end + TRAIL_S);
            WordState { opacity, ..steady }
        }
        Animation::WordSweep | Animation::WordUnderline => WordState {
            fill: ramp(t, w.start, (w.end - w.start).max(MIN_SAID_S)),
            ..steady
        },
        Animation::Typewriter => {
            // Letter by letter: the steps are whole letters, so a frame only changes when one appears.
            let typing = (w.end - w.start).clamp(MIN_SAID_S, MAX_TYPING_S) * TYPE_SHARE;
            let typed = ramp(t, w.start, typing);
            let letters = w.chars.max(1) as f32;
            WordState {
                on,
                fill: (typed * letters).ceil() / letters,
                ..steady
            }
        }
        Animation::WordBounce => {
            let lift = pulse(t, w, MOTION_S, overshoot);
            WordState {
                on,
                scale: 1.0 + BOUNCE * lift,
                tilt: lean(w) * BOUNCE_TILT * lift,
                ..steady
            }
        }
        Animation::LyricFocus => {
            // Soft and dim until said; the word being said is sharp and bright; a word already said
            // stays sharp and readable. It does not change size: the line stays still.
            let lit = pulse(t, w, MOTION_S, linear);
            let said = reached(t, w, MOTION_S);
            WordState {
                on: lit,
                opacity: lerp(FOCUS_DIM, 1.0, 0.6 * said + 0.4 * lit),
                soften: 1.0 - said,
                ..steady
            }
        }
        Animation::LineBar => WordState {
            opacity: 0.35 + 0.65 * reached(t, w, MOTION_S),
            ..steady
        },
        Animation::Stickers => WordState {
            scale: 1.0 + STICKER_LIFT * pulse(t, w, MOTION_S, overshoot),
            tilt: lean(w) * STICKER_TILT,
            ..steady
        },
        Animation::WordSlam => {
            // Dropped in from twice its size and landed in 0.12 s, no overshoot, visible from
            // the first 40% of the drop; nothing before it is said.
            let p = reached(t, w, SLAM_S);
            WordState {
                on,
                scale: lerp(SLAM_FROM, 1.0, ease_out_quad(p)),
                opacity: (p / SLAM_FADE).min(1.0),
                ..steady
            }
        }
        Animation::Drift => {
            // Fades in out of a blur as it starts; the glow brightens while it is said.
            let p = reached(t, w, DRIFT_IN_S);
            WordState {
                on,
                opacity: p,
                soften: (1.0 - p) * DRIFT_SOFT / FOCUS_BLUR,
                ..steady
            }
        }
        Animation::BlurIn => {
            // Out of a blur in a few frames, then still: nothing moves, nothing glows.
            let p = reached(t, w, BLUR_IN_S);
            WordState {
                opacity: p,
                soften: (1.0 - p) * DRIFT_SOFT / FOCUS_BLUR,
                ..steady
            }
        }
        Animation::LetterRise => WordState {
            on,
            enter: ramp(t, w.start - LEAD_S, rise_timing(w).1),
            ..steady
        },
        Animation::WordPress => WordState {
            on,
            press: pulse(t, w, MOTION_S, overshoot),
            ..steady
        },
        // A composed look is drawn from the time itself (`fx`): its state says only which words
        // have started, which is what changes between its still frames.
        Animation::Glint
        | Animation::Weight
        | Animation::Saber
        | Animation::Signal
        | Animation::Trailer
        | Animation::Marker
        | Animation::Decode
        | Animation::Rays
        | Animation::Echo
        | Animation::Reveal
        | Animation::Depth
        | Animation::Liquid
        | Animation::Elastic
        | Animation::Split
        | Animation::Block
        | Animation::Beat
        | Animation::Flap
        | Animation::Count
        | Animation::Scroll
        | Animation::Reel
        | Animation::Fill
        | Animation::Snap
        | Animation::Pulse
        | Animation::Knockout
        | Animation::Mirror
        | Animation::Fold
        | Animation::Embers
        | Animation::Shatter
        | Animation::Spray
        | Animation::Resolve
        | Animation::Morph
        | Animation::Ripple
        | Animation::Neon
        | Animation::Spotlight => WordState {
            enter: if t >= w.start - LEAD_S { 1.0 } else { 0.0 },
            ..steady
        },
    }
}

/// The gap between one letter's start and the next's, and the whole entrance, for a word.
pub(super) fn rise_timing(w: &Placed) -> (f32, f32) {
    let n = w.clusters.len().max(1) as f32;
    let said = (w.end - w.start).max(MIN_SAID_S);
    let stagger = RISE_STAGGER_S.min(said * 0.5 / n).min(RISE_SPREAD_S / n);
    (stagger, (n - 1.0) * stagger + RISE_S)
}

/// The parts of a word that are drawn on their own: each an outline, how far down it sits (in
/// pixels) and how visible it is. The whole word as one part, except while its letters rise.
pub(super) fn parts<'a>(
    w: &'a Placed,
    st: &WordState,
    fs: f32,
    rising: bool,
) -> Vec<(&'a Path, f32, f32)> {
    if rising && st.enter < 1.0 {
        let (stagger, total) = rise_timing(w);
        let letters: Vec<&Path> = if w.clusters.is_empty() {
            w.glyphs.iter().collect()
        } else {
            w.clusters.iter().collect()
        };
        return letters
            .into_iter()
            .enumerate()
            .filter_map(|(i, path)| {
                let p = ramp(st.enter * total, i as f32 * stagger, RISE_S);
                (p > 0.0).then(|| (path, RISE_FROM * fs * (1.0 - overshoot(p)), p))
            })
            .collect();
    }
    w.glyphs.iter().map(|g| (g, 0.0, 1.0)).collect()
}

/// What an animation is, apart from how a word's state moves in time (`word_state`): the facts the
/// layout and the drawing read about it. Adding an animation is its entry in `Animation::traits` and
/// its arm in `word_state`; the exhaustive match refuses to compile until both exist.
pub(super) struct AnimTraits {
    /// Each word sits on a box of its own (a highlight, a sticker), so the line is padded for it.
    pub boxed: bool,
    /// Room the effect needs past the block, as `(font size, frame scale) -> pixels`: a blur's
    /// spread, a turned word's corners, the bar under the line.
    pub reach: fn(f32, f32) -> f32,
    /// How far a word grows past its slot at most, as a share of the line: room the line's bounds keep.
    pub lift: f32,
    /// Whether the word being said is turned toward the highlight colour.
    pub lights: bool,
    /// Drawn by `fx` from layers at the time itself, instead of from the words' states.
    pub composed: bool,
    /// The line's box spans the frame's width: words that slide in from the side or stretch past it.
    pub wide: bool,
    /// The line is one row however long it is (it runs past the frame and glides).
    pub one_row: bool,
}

fn reach_none(_fs: f32, _k: f32) -> f32 {
    0.0
}
/// The soft words' blur.
fn reach_focus(fs: f32, k: f32) -> f32 {
    fs * FOCUS_BLUR * 3.0 * k
}
/// A turned word's corners.
fn reach_corners(fs: f32, k: f32) -> f32 {
    fs * 0.15 * k
}
/// The bar under the line.
fn reach_bar(fs: f32, _k: f32) -> f32 {
    fs * (BAR_GAP + BAR_THICK + 0.05)
}
fn reach_rise(fs: f32, k: f32) -> f32 {
    fs * RISE_FROM * k
}
fn reach_jolt(fs: f32, k: f32) -> f32 {
    fs * JOLT * 1.5 * k
}
fn reach_drift(fs: f32, k: f32) -> f32 {
    fs * (DRIFT_BOB + DRIFT_SOFT * 3.0) * k
}
fn reach_soften(fs: f32, k: f32) -> f32 {
    fs * DRIFT_SOFT * 3.0 * k
}
/// A composed look's light, motion and the shapes it draws round the words, as shares of the font size.
macro_rules! reach_of {
    ($($name:ident = $share:expr),* $(,)?) => {
        $(fn $name(fs: f32, k: f32) -> f32 {
            fs * $share * k
        })*
    };
}
reach_of!(
    reach_tight = 0.3,
    reach_near = 0.45,
    reach_some = 0.6,
    reach_mid = 0.9,
    reach_far = 1.3,
    reach_beams = 1.6,
    reach_saber = 1.8,
    reach_title = 2.2,
    reach_shards = 2.5,
);

/// A composed look's traits: how far it reaches and lifts its words.
const fn fx(reach: fn(f32, f32) -> f32, lift: f32) -> AnimTraits {
    AnimTraits {
        boxed: false,
        reach,
        lift,
        lights: false,
        composed: true,
        wide: false,
        one_row: false,
    }
}

/// A composed look whose words come in from the side or stretch past the block.
const fn wide(reach: fn(f32, f32) -> f32, lift: f32) -> AnimTraits {
    AnimTraits {
        wide: true,
        ..fx(reach, lift)
    }
}

impl Animation {
    pub(super) const fn traits(self) -> AnimTraits {
        let plain = AnimTraits {
            boxed: false,
            reach: reach_none,
            lift: POP,
            lights: false,
            composed: false,
            wide: false,
            one_row: false,
        };

        let lit = AnimTraits {
            lights: true,
            ..plain
        };
        match self {
            Animation::None | Animation::WordFade | Animation::WordSweep => plain,
            Animation::WordUnderline | Animation::Typewriter => plain,
            Animation::WordHighlight | Animation::WordPop | Animation::WordPress => lit,
            Animation::HighlightBox | Animation::HighlightSlide => AnimTraits {
                boxed: true,
                ..plain
            },
            Animation::Stickers => AnimTraits {
                boxed: true,
                reach: reach_corners,
                lift: STICKER_LIFT,
                ..plain
            },
            Animation::WordBounce => AnimTraits {
                reach: reach_corners,
                lift: BOUNCE,
                ..lit
            },
            Animation::LyricFocus => AnimTraits {
                reach: reach_focus,
                ..lit
            },
            Animation::LineBar => AnimTraits {
                reach: reach_bar,
                ..plain
            },
            Animation::LetterRise => AnimTraits {
                reach: reach_rise,
                ..lit
            },
            Animation::WordSlam => AnimTraits {
                reach: reach_jolt,
                lift: SLAM_FROM - 1.0,
                ..lit
            },
            Animation::Drift => AnimTraits {
                reach: reach_drift,
                lift: DRIFT_PUSH,
                ..lit
            },
            Animation::BlurIn => AnimTraits {
                reach: reach_soften,
                ..plain
            },
            Animation::Glint => fx(reach_far, 0.15),
            Animation::Weight => fx(reach_tight, 0.15),
            Animation::Saber => fx(reach_saber, 0.0),
            Animation::Signal => fx(reach_mid, 0.0),
            Animation::Trailer => fx(reach_title, 0.0),
            Animation::Marker => fx(reach_some, 0.06),
            Animation::Decode => fx(reach_mid, 0.0),
            Animation::Rays => fx(reach_beams, 0.08),
            Animation::Echo => wide(reach_near, 0.32),
            Animation::Reveal => fx(reach_near, 0.0),
            Animation::Depth => fx(reach_some, 0.1),
            Animation::Liquid => fx(reach_beams, 0.0),
            Animation::Elastic => fx(reach_near, 0.14),
            Animation::Split => wide(reach_near, 0.0),
            Animation::Block => fx(reach_tight, 0.0),
            Animation::Beat => fx(reach_tight, 0.5),
            Animation::Flap => fx(reach_near, 0.0),
            Animation::Count => fx(reach_some, 0.12),
            Animation::Scroll => AnimTraits {
                one_row: true,
                ..wide(reach_near, 0.0)
            },
            Animation::Reel => fx(reach_some, 0.0),
            Animation::Fill => fx(reach_near, 0.0),
            Animation::Snap => wide(reach_tight, 0.0),
            Animation::Pulse => fx(reach_beams, 0.14),
            Animation::Knockout => fx(reach_some, 0.1),
            Animation::Mirror => fx(reach_mid, 0.04),
            Animation::Fold => fx(reach_tight, 0.2),
            Animation::Embers => fx(reach_title, 0.0),
            Animation::Shatter => wide(reach_shards, 0.5),
            Animation::Spray => fx(reach_some, 0.0),
            Animation::Resolve => fx(reach_near, 0.0),
            Animation::Morph => wide(reach_near, 0.0),
            Animation::Ripple => fx(reach_some, 0.0),
            Animation::Neon => fx(reach_far, 0.0),
            Animation::Spotlight => fx(reach_mid, 0.0),
        }
    }
}

impl Scene {
    pub(super) fn active_line(&self, t: f32) -> Option<usize> {
        let ls = &self.lines;
        ls.iter()
            .position(|l| t >= l.start && t <= l.end + LINE_HOLD_S)
            .or_else(|| ls.iter().rposition(|l| t > l.end && t < l.end + LINE_GAP_S))
    }

    pub(super) fn key(&self, t: f32) -> FrameKey {
        let line = self.active_line(t);
        let states = line.map_or(vec![], |i| {
            self.lines[i]
                .words
                .iter()
                .map(|w| word_state(self.style.animation, w, t))
                .collect()
        });
        let guide = line.and_then(|i| self.guide(&self.lines[i], t));
        let motion = line.map_or(LineMotion::STILL, |i| LineMotion {
            jolt: self.jolt(&self.lines[i], t),
            drift: self.drift(&self.lines[i], t),
        });
        let anim = self.style.animation;
        let clock = line
            .filter(|&i| anim.traits().composed && fx::moving(anim, &self.lines[i], t))
            .map_or(0, |_| 1 + t.to_bits());
        let float = line.map_or(STILL_FLOAT, |i| self.float(i, t));
        FrameKey(line, states, guide, motion, clock, float.map(f32::to_bits))
    }

    /// How line `i` floats at `t`, about the middle of its block: (across, down, in pixels; scale;
    /// degrees). The wander follows the clock, not the line, so a new line carries on from where
    /// the last one was; only its growing in is its own.
    pub(super) fn float(&self, i: usize, t: f32) -> [f32; 4] {
        let amount = self.style.floating.clamp(0.0, 1.0);
        if amount <= 0.0 {
            return STILL_FLOAT;
        }
        let at = t * FLOAT_HZ;
        let reach = FLOAT_REACH * amount * self.style.font_size;
        let grow = ease_out_quad(ramp(t - self.lines[i].start, 0.0, FLOAT_POP_S));
        [
            reach * wiggle(at, 0),
            reach * wiggle(at, 1),
            (1.0 + FLOAT_BREATHE * amount * wiggle(at, 3))
                * lerp(1.0 - FLOAT_POP * amount, 1.0, grow),
            FLOAT_TILT_DEG * amount * wiggle(at, 2),
        ]
    }

    /// How the line floats at `t`: (across, down, scale) about the middle of the line. It pushes in
    /// over the line's life, and bobs slowly (a polynomial wave, not a sine).
    pub(super) fn drift(&self, line: &Line, t: f32) -> [f32; 3] {
        if self.style.animation != Animation::Drift {
            return NO_DRIFT;
        }
        let grow = ramp(t, line.start, line.end - line.start + LINE_HOLD_S);
        let phase = (t - line.start) / DRIFT_PERIOD_S + 0.25;
        [
            0.0,
            DRIFT_BOB * self.style.font_size * wave(phase),
            lerp(1.0, 1.0 + DRIFT_PUSH, grow),
        ]
    }

    /// How far the line is knocked at `t`, in pixels: each word landing pushes it down, the knock
    /// dying away to nothing (a polynomial envelope, not a sine, so every build agrees).
    pub(super) fn jolt(&self, line: &Line, t: f32) -> [f32; 2] {
        if self.style.animation != Animation::WordSlam {
            return [0.0; 2];
        }
        let landed = |w: &Placed| w.start - LEAD_S + SLAM_S;
        let Some(w) = line
            .words
            .iter()
            .filter(|w| landed(w) <= t)
            .max_by(|a, b| landed(a).total_cmp(&landed(b)))
        else {
            return [0.0; 2];
        };
        let left = 1.0 - (t - landed(w)) / JOLT_S;
        if left <= 0.0 {
            return [0.0; 2];
        }
        [0.0, JOLT * self.style.font_size * left * left]
    }

    /// The sliding box or the line bar at `t`, for the animations that have one.
    pub(super) fn guide(&self, line: &Line, t: f32) -> Option<Guide> {
        match self.style.animation {
            Animation::HighlightSlide => {
                let words = &line.words;
                let at = words.iter().rposition(|w| t >= w.start - LEAD_S)?;
                let (from, to) = (&words[at.saturating_sub(1)], &words[at]);
                let travel = overshoot(ramp(t, to.start - LEAD_S, SLIDE_S));
                let (a, b) = (from.slot, to.slot);
                Some(Guide {
                    rect: [
                        lerp(a.x(), b.x(), travel),
                        lerp(a.y(), b.y(), travel),
                        lerp(a.width(), b.width(), travel),
                        lerp(a.height(), b.height(), travel),
                    ],
                    // It fades in under the first word and is simply there after.
                    alpha: reached(t, &words[0], COLOUR_S),
                    radius: self.word_radius * lerp(from.size, to.size, travel),
                })
            }
            Animation::LineBar => {
                let done = ramp(t, line.start, (line.end - line.start).max(MIN_SAID_S));
                let a = line.anchor;
                let fs = self.style.font_size;
                Some(Guide {
                    rect: [
                        a.x(),
                        a.bottom() + fs * BAR_GAP,
                        a.width() * done,
                        (fs * BAR_THICK).max(2.0),
                    ],
                    alpha: 1.0,
                    radius: 0.0,
                })
            }
            _ => None,
        }
    }
}

/// Smooth noise in time, about -1 to 1, as After Effects' wiggle: two octaves of gradient noise,
/// the slow one leading. `channel` picks an unrelated one (across, down, a turn, a size). It is
/// polynomials and integer hashing only, so every build agrees.
fn wiggle(x: f32, channel: u32) -> f32 {
    (gradient_noise(x, channel) + 0.5 * gradient_noise(2.03 * x + 17.0, channel + 8)) / 1.5 * 2.0
}

/// Perlin's noise in one dimension: a slope at each whole number, from a hash, eased between.
fn gradient_noise(x: f32, channel: u32) -> f32 {
    let cell = x.floor();
    let f = x - cell;
    let slope = |n: f32| 2.0 * hashed(n as i32, channel) - 1.0;
    let fade = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    lerp(slope(cell) * f, slope(cell + 1.0) * (f - 1.0), fade)
}

/// A number from 0 to 1 that only `n` and `k` decide, the same on every build.
fn hashed(n: i32, k: u32) -> f32 {
    let mut h = (n as u32).wrapping_mul(0x9E37_79B9) ^ k.wrapping_mul(0x85EB_CA6B);
    h ^= h >> 15;
    h = h.wrapping_mul(0x2C1B_3C6D);
    h ^= h >> 12;
    (h >> 8) as f32 / (1u32 << 24) as f32
}
