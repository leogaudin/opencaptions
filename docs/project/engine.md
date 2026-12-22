---
title: "The caption engine"
description: "How the Rust caption engine lays out and draws captions for the browser preview, the export and the iPhone app: scenes, animations, looks, fonts, colour, the C ABI and the render server."
sidebar:
  order: 3
---

# The caption engine

`apps/engine` is one Rust library (rustybuzz shaping, tiny-skia drawing) with three builds:

- **natively**, linked into the render server;
- **to WebAssembly**, drawing the editor preview over the HTML `<video>`;
- **as a static library**, for the iOS app.

**The transcript is its own crate.** `apps/engine/transcript` (`opencaptions-transcript`), in the same Cargo
workspace, is what a transcript is and what is done to one without drawing it: the words and segments the apps and
the server exchange, how speech pauses (`speech.rs`) and where sentences and clauses end (`text.rs`), a speech
model's pieces made into words (`tokens.rs`) and subtitle files read into words (`subtitles.rs`). It knows nothing of
drawing; the engine depends on it for the words it draws and cuts into lines. Both ship in the one library each
build makes, behind the one C ABI (`src/lib.rs`), so a host links a single file.

**The preview is the export.** It is the same code with the same font files, and its arithmetic is
deterministic (an integer blur, no platform maths), so every build produces byte-identical frames. That is tested:
`testdata/frames.json` holds a scene for every look and the fingerprint of its frames, and the native test, the
WebAssembly build (`make test-engine-wasm`, through the file the browser loads) and the Apple build (`FramesTests`)
all have to draw them. Nothing else may draw captions. The [architecture](./architecture.md) page says where the engine sits in the whole system,
and [a post on the blog](https://opencaptions.app/blog/the-preview-is-the-export/) tells the story, with this test running in the page.

The drawing is `src/scene/`:

- `layout.rs` places the words;
- `anim.rs` says what each is doing at a time `t` (and holds `Animation::traits`, each animation's static facts);
- `draw.rs` paints a line in passes (backdrops, glow, shadow, words, bar);
- `pixels.rs` holds the blur and the pixel helpers, `text.rs` the shaping, `renderer.rs` the frame loop and its
  caches;
- `mod.rs` holds the tuning constants and shared types, and `ease.rs` the easing.

## Scenes and captions

- **Scene.** `oc_scene_new` lays out the transcript once for a style and a frame size and returns a handle
  (`oc_scene_free` releases it). `render(t)` then draws one frame, redrawing only the area that changed, and
  reports the band of rows it changed (`oc_changed_top`/`_bottom`; the whole frame after a new scene), so the web
  preview copies and draws just that band while a video plays.
- **Lines.** A line is the transcript's words in reading order (`model::cut`, the one rule the scene, the
  editors' line list and subtitle files share). A line must end where the speaker paused, so words said minutes
  apart never share a caption, and after a sentence that the next word does not carry on in lowercase (the
  marks that end one are listed, for the scripts the models write; a word with a dot inside, "U.S.", ends
  none). Between two such breaks the words take as few lines as `words_per_line` allows, as even as they can
  be, each ending on a clause mark (a comma) when one is a word from the even cut. There is no list of words:
  only punctuation and timing decide, in every language alike. A pause is a silence of three times the usual start-to-start time between words in
  that transcript, so it is judged against the speaker's tempo and not a clock (the transcript crate's
  `speech::pauses`; the API's copy is
  held to the same cases in `apps/engine/testdata/pauses.json`). A line holds through short gaps and clears in long
  ones. `oc_active_index` is the flat index of the showing line's first word, not its number, because lines are not
  all the same length.
- **Timing offset.** One global nudge of every caption against the audio (`caption_offset_ms`, positive is later,
  times clamp at zero) is part of the scene, so the preview and the export shift identically. The edit calls take it
  too: they report times as shown and write them back unshifted.
- **Words from a speech model's pieces.** The transcript crate's `tokens.rs` (`oc_words_from_tokens`,
  `oc_segments_from_words`) makes
  Parakeet's timed SentencePiece pieces into words (a leading space or ▁ starts one; a word's confidence is the
  geometric mean of its pieces'; none overruns the next) and the words into segments ending at sentence ends
  (`text::ends_sentence`). The iPhone app and the agent run it; the server's `sherpa.py` mirrors it, and both are
  held to `testdata/token-words.json`.
- **Subtitle files, read.** The transcript crate's `subtitles::import` (`oc_import_subtitles`) puts an SRT or WebVTT file's words in a
  transcript's place, for captions from subtitles someone already has: UTF-8, UTF-16 by its byte order mark,
  else Latin-1; markup is dropped; each cue is a segment whose words share it by their length, or take the
  starts WebVTT's word tags give (so a file written here comes back with its timing). Cues are read in order,
  one after the other, each word given at least `MIN_WORD_S`, and none past the transcript's duration (the
  video's). The web's new-project form and text dialog, the iPhone's Transcribe sheet and the agent's
  `--transcript` all read files this way.
- **Subtitle files.** SRT and VTT are written here too (`subtitles.rs`, `oc_subtitles`): a cue is a caption line as
  the scene cuts it, with the offset applied, so a file lines up with the picture. The server answers
  `POST /subtitles` with it, and the iPhone app calls it natively.
- **Position.** `position_x`/`position_y` are the normalized centre of the caption block, clamped so it stays in
  frame. The editor drags the block and hit-tests words using the geometry the engine reports (`active_*`).
  Dragging is magnetic: `snap_axis` pulls the block's start, middle and end to the frame's near margin, its centre
  and its far margin (the margin is 6% of the width, the same distance down as across) when one is within a few
  screen pixels, so a caption can sit centred or flush against either margin whatever its width. The editor passes
  the axis's size, the pull in pixels, the block's length and which part of it `position` holds (the start for
  `align: left`, the end for `right`, else the middle), then draws a guide at the line returned while snapped, so
  every editor snaps the same way.
- **Edits.** Cutting captions, retiming a word edge and editing a word live in the engine (`edit.rs`). A word is
  edited one at a time (renamed, or deleted by clearing it): text with spaces stays one word, timed and drawn as one,
  because splitting a word would invent timings. `merge_words` joins words heard apart ("fun guys" for "fungi") into
  one spanning them all; the agent's `fix_words` calls it. `replace_words` puts words in the place of every run
  of others, whatever their case and the punctuation around them, each new word standing for one it replaces
  (its timing, fields and punctuation), the last for the rest of the run, so it invents no timing either; the
  editors' Replace words and the agent's `replace_words` call it. The web calls them through WebAssembly, and
  the phone calls the same code natively.
- **Another language.** `subtitles::reword` gives each segment other words (the app's Translate captions), timed across
  the segment by their length as a subtitle file's cue is. Words are joined, on the picture and in text, as their
  script writes them (`text::spaced`): Chinese, Japanese, Thai, Lao, Burmese and Khmer have no space between two words,
  except in a look that puts each word in a box of its own.
- **Phrases.** Those scripts have no words to light up one by one, and speech models disagree on what one is: Whisper
  gives a word a character, others a sentence in one, wider than the picture. `phrases::regroup` makes both into phrases
  (BudouX's models, `phrases::cuts`), each timed by its characters. It runs on every transcription (in `tokens::words`, and
  `oc_rephrase` for the app's other models), and a subtitle file and a translation are cut the same way. The server's
  `phrases.py` mirrors it with the same version of the BudouX package, held to `testdata/phrases.json` and `regroup.json`.

## Styles

All of a style is the engine's, so the preview and the export agree.

### Animations

There are fifty: the eighteen below, drawn from each word's state, and thirty-two composed looks
(see [Composed looks](#composed-looks)). Each is an entry in `Animation::traits` (whether its words sit on a box, how far the effect
reaches past the block, how far a word grows past its slot, whether the word being said takes the highlight
colour) and an arm in `word_state`; the exhaustive matches refuse to compile until a new one has both.

| Animation | What it does |
|---|---|
| `word_highlight` | The word being said turns to the highlight colour. |
| `highlight_box` | The word being said sits on a box. |
| `word_pop` | The word pops past its size. |
| `word_fade` | Each word fades in. |
| `word_sweep` | Karaoke: the highlight fills each word left to right as it is said. A sweep paints each letter once, the highlight on the side it has passed and the plain colour on the rest, so no soft edge of the plain word shows round it. |
| `word_underline` | An underline fills as the word is said. |
| `typewriter` | Typed out letter by letter with a cursor. The steps are whole letters, so a frame changes only when one appears. |
| `none` | Nothing moves: subtitles. |
| `word_bounce` | Bounced up past its size, leaning left and right in turn. |
| `lyric_focus` | Brought into focus out of a dim blur; the words already said stay sharp. |
| `highlight_slide` | Lit by one box that slides from word to word. |
| `line_bar` | A bar under the line fills as the line is spoken. |
| `stickers` | Each word on its own tilted label. |
| `letter_rise` | Its letters rise into place one after another as it is said. One outline per grapheme cluster, grouped by the shaper's cluster index, in reading order; a word in a connected script, where the letters join or reorder, is one cluster and rises as a piece. The word is hidden until its start, and its shadow and glow follow the letters. |
| `word_slam` | Dropped in from 1.7 times its size over 0.12 s with no overshoot, and the whole line is jolted as it lands: a knock of about 3.5% of the font size that dies away over 0.15 s along a fixed direction by the word's place (a polynomial envelope, no sine). The knock is part of the frame's identity. |
| `word_press` | Raised out of the page as it is said: its solid shadow grows from nothing to the full extrusion, and the other words stay flat. |
| `drift` | Brought into focus out of a blur while the whole line pushes in about 6% over its life and bobs by 2% of the font size over 3 s. The line's motion is a transform applied to every word and part of the frame's identity; its wave is a polynomial. The word being said glows brighter, the halo's alpha scaled from 55% to 100%. |
| `blur_in` | Each word comes out of a short blur (0.12 s) as it is said; nothing moves and nothing glows. Drift's entrance alone. |

- The motion is eased with the engine's own arithmetic, never a platform sine, so the builds agree to the byte.
- The line's bar and the sliding box are one shape per line (`Guide`), part of the frame's identity, so a frame is
  redrawn when they move.
- The finished shadow and glow layers are kept while the line's words, jolt and drift are unchanged. A drifting glow
  is laid down three times into its layer once and carried by the line's transform each frame, because rebuilding
  it every frame cost most of the frame.

### Composed looks

Glint, Weight, Saber, Signal, Trailer, Marker, Decode, Rays, Echo, Reveal, Depth, Liquid, Elastic,
Split, Block, Beat, Flap, Count, Scroll, Reel, Fill, Snap, Pulse, Knockout, Mirror, Fold, Embers,
Shatter, Spray, Resolve, Morph and Ripple are built in `src/scene/fx/` the way a motion designer stacks layers in After Effects, and drawn from the
time itself rather than from a word's state (`traits().composed`).

- **Building blocks** (`fx/kit.rs`). Light is a bloom: the emission tinted, blurred at a few spreads and
  added (`BlendMode::Plus`) inside the caption layer, which is then laid over the video. Motion blur is a
  shutter: the look drawn at several instants a little apart, summed exactly in integers and averaged. A
  wide blur shrinks the layer, blurs it small with boxes chosen to spread as far as the real blur, and draws
  it back up. Every blur works in 1/256ths of a byte and is rounded to bytes once, against a fixed dither
  from each pixel's place: rounded at every pass, a glow's faint tail fell into flat steps, rings that an
  HDR screen made plain. Shadows and lights are worked only round the ink (`cut_out`), which is most of their cost.
  Easing, sines and 2 to a power are written with plain f32 arithmetic (series and folding, no platform
  maths), and noise is an integer hash, so every build draws the same bytes; the WebAssembly check holds them.
- **Colours** come from the style: letters are `text_color`, the highlight colours are what a look paints in,
  `fill_colors` is a gradient over the letters (Liquid makes a polished metal from its first and last),
  `glow_color` is the light (`glow_blur` is not needed), and the outline and shadow are the style's own.
- **Kept frames.** A composed look's key holds the time while the look moves (`fx::moving`: within a span of
  each word's start that the look sets, or always for Trailer, Rays, Depth, Liquid, Saber and Pulse, whose
  light, grain or camera never rests) and nothing while it is still, so a still frame is not redrawn. A test
  draws every composed look frame after frame through a caption and holds each to a fresh scene's.
- **Layout.** Words keep their slots; the looks that need more get it at layout time: each word's letters
  with their pens and advances (Trailer's tracking, Flap's tiles, Decode, Count), a variable face shaped at
  three weights and blended point by point between them (Weight, which then reflows each row every frame),
  the face's letters and digits for what a word turns through (Flap, Decode, Count), one row however long
  (Scroll), and a box the frame's width for words that come in from the side (Split, Echo, Snap, Scroll).
  A Morph line's box also reaches as far up and down as the line before it, which it draws as it turns out of it.
- **Morph** (`fx/morph.rs`) is the one look that moves between lines. Both lines' letters become signed
  distance fields, measured as a chamfer distance in whole numbers (steps of 3 across, 4 diagonally), and the
  edge of their blend is drawn, with a swell halfway so shapes that do not overlap run together; the outline
  is the same field a little further out. The edge pixels take their distance from their coverage, so the
  first frame of a change matches the letters exactly.
- **Ripple** (`fx/ripple.rs`) moves each letter on its own, from the letter outlines layout keeps for it as
  for Letter Rise. Each word, as it starts, sends a wave out in a circle from its middle at 14 font sizes a
  second; a letter the front has passed rides the sum of the waves still running, up and down by the sine of
  how far behind the front it is, and leans with the wave's slope. A wave halves every 0.3 s and every 6 font
  sizes it runs, and stops after 1.5 s, so the line is still between words.

### The voice's loudness

Pulse follows how loudly each word is spoken. The loudness is measured once from the video's audio, beside
the transcript and on its clock, and kept in it (`Transcript.loudness`: 60 levels a second as base64 bytes),
so the preview and the export read the same values (`src/loudness.rs`): the audio band-passed to the voice
(250 to 3,500 Hz), its level in decibels every sixtieth of a second, counted only while a word is said (with
0.03 s either side, so music between words moves nothing), placed against the loudest words (the 95th
percentile) over 18 dB, with a quick rise and an eased fall. The phone and the `opencaptions` package measure
with the engine's meter (`oc_loudness_new`, `_push`, `_finish`); the server filters with FFmpeg and holds its
copy of the last step to the engine's answers (`testdata/loudness.json`). A transcript without it (made
before, or imported) still draws: the word being said swells on its timing alone.

### Beside the animation

- **Outline.** A stroke around the letters.
- **Shadow.** A blur and an offset. A shadow with no blur is solid and is drawn as an extrusion: the letters carried
  from where they are to the offset a pixel at a time, so it reads as their outline continued. `extrude_shade`
  darkens a solid shadow with depth: its stamps are laid from the back forward, so each pixel takes the colour of the
  nearest stamp that covers it, and the first step is lightened as a lit edge.
- **Glow.** A blurred halo in its own colour, laid down three times to read as light.
- **Upper case.** Drawn, never stored: the transcript is untouched.
- **Italic.** The family's real italic face when it has one; otherwise the upright face sheared by about 11
  degrees, so any font leans and no italic file has to be fetched (`FontBook::styled`).
- **Fill colours.** `fill_colors` paints each word with a vertical gradient from the top of the em box to the
  baseline.
- **Optional fields.** Every field after `shadow_color` is optional with a default of "off", so a style that lacks
  it opens as if it were off.

### Alignment and spacing

`align` is `center`, `left`, `right` or `justify`.

- Rows sit centred, against the block's left edge or against its right edge. `left` and `right` also hold the block
  by that edge (`position_x` is the edge, so a line of other words starts where the last one did), and the clients
  move the block to the edge, or back to the middle, when the alignment changes (`positionOnAlign` on the web,
  `positionX(afterAligning:)` on iOS).
- `letter_spacing` (a share of the font size, after every letter but the last) and `stretch` (a horizontal scale of
  the outlines and advances) reshape any face. Both are applied where the text is shaped, and a default leaves every
  frame unchanged.
- A word marked `"emphasis": true` is set 1.35 times larger (`EMPHASIS`) on its row's baseline: its slot, line box and
  outlines are scaled at layout, and its `size` carries the factor, so every look draws it larger with no look of
  its own knowing. `edit::emphasize` sets and clears the mark (`oc_emphasize_word`), and `emphasis::auto` picks a word
  for each sentence from measures alone, with no list of words (`oc_auto_emphasize`).
- **Justify** cuts rows at 0.55 of the usual width, then scales each row up to the widest row's natural width, at
  most three times, and stacks them with leading of 1.0 of each row's own size. A word's `size` (its row's scale) is
  what every animation uses wherever it would use the font size: the underline's thickness, the cursor, the sliding
  box's corner, a label's radius, the blur of a soft word, how far a letter rises, and the outline, shadow and
  extrusion, so every animation works in a stack.

### Highlight colours

`highlight_colors` is a list of one to four hex colours, the first the primary (a row of pickers with a plus and a
remove, on both editors).

- A look that marks each word (the lit word, a box, a label, an underline, the cursor) takes the colours in turn,
  word by word.
- A single shape (the sliding box, the bar) is the primary.
- A sweep runs through all of them as a gradient across the line.

### Blend

- `blend` is how the caption's colours mix with the video under it: Photoshop's layer blend modes (Darken,
  Multiply, Lighten, Screen, Color Dodge, Overlay, Hard Light, Difference, Exclusion), by the W3C's
  formulas, in gamma-encoded sRGB. The engine draws the caption the same whatever the blend; every host lays it
  down: the render server and the agent with FFmpeg (`encode::plan`: the band of the video is cropped, blended
  with the caption's colours by FFmpeg's `blend` filter, and laid back through the caption's coverage), the app's
  export with Core Image (`CIImage.laid(over:blend:)`), and the previews with CSS `mix-blend-mode` and a layer's
  `compositingFilter`.
- `testdata/blends.json` gives what each mode makes of a caption pixel over a video pixel. The engine's tile
  blending (tiny-skia), FFmpeg (the agent's tests run the real plan), and Core Image and Core Animation (the
  Kit's tests) are held to it. Soft Light is left out because FFmpeg's differs from the W3C's, Color Burn
  because Core Animation's darkens a half-covered pixel far past it, and Hue, Saturation, Color and
  Luminosity because FFmpeg has none.
- A blend is laid in SDR: an HDR source is tone-mapped for it, as for a codec that cannot carry HDR. Over a
  green screen the caption is drawn as usual. The app never blends a video that carries the free tier's mark,
  which Multiply would hide, so the blends are Pro there.
- Normal compositing is in gamma-encoded sRGB too, everywhere: a caption's half-transparent box is the same
  grey on the server, in the browser and in the app's export (Core Image works in linear light, so the export
  converts the frame and the caption around the compositing).

### Presets and tiles

- **Presets** are data (see [Data](./architecture.md#data)). Among them: Purple Punch (a box that slides between
  words), Karaoke, Bold (Montserrat Black, in capitals with a thick black outline carried out into a hard dark
  extrusion with a little shading), Boom (the word being said grows and is drawn over its neighbours), Plain,
  Typewriter, Handwritten (a marker stroke laid under the words as they are said), Poster (a stack of rows scaled to
  one width) and Title Card (condensed bold serif capitals flush left on a sharp black box).
- **Tiles.** The preset tiles, and the choices in the Background, Animation and Blend tabs, are drawn by the
  engine in one call (`tile::tile`, `oc_tile`) for the web and the app alike: a sample caption at one size,
  centred in a phone-shaped frame and cropped to the band around it, while its middle word is said. Each shows its
  real font, colours and highlight, and the preview's scene is not touched. A look that blends is laid over the
  card the editors show tiles on and a light half beside it, so the tile shows what it does to lights and darks.
  A background with no opacity is given a visible one when chosen.

## Fonts

- Inter, Poppins (ExtraBold, the default preset's), Montserrat (Black, the Bold preset's), Nimbus Roman (Bold, the
  Title Card's: a clone of Times Bold, AGPL with URW's font exception) and Instrument Serif (Trailer's and Mirror's)
  are bundled. Inter is the glyph fallback, so an offline install still draws.
- Any Google Fonts family can be chosen: the API fetches it once, keeps it in the store (`fonts/`), and gives the
  preview and the engine the same file. A bundled face wins over a requested one, and fallback only reaches
  bundled faces.
- The font row opens a list of the fonts in use, each name in its own face (a name-only subset fetched from Google,
  a few KB), and "More fonts" opens the whole Google Fonts catalog (the same one the server lists), searchable.
- Variable fonts are drawn at weight 800.

## Colour

SDR sources render in BT.709. HDR sources (PQ, HLG) are either tone-mapped to SDR or kept HDR at 10-bit BT.2020,
with captions at reference white.

## The C ABI

One C ABI for every caller, prefixed `oc_` and declared in `include/opencaptions_engine.h`. A test keeps the header
and the exports in step.

- Inputs are byte buffers from `oc_alloc`; outputs land in a result buffer.
- Fonts are one book per process and a scene is a handle, so a preview and the word card (one WebAssembly
  module on the web page) each hold their own; a tile is drawn in a call of its own.
- Calls may come from any thread (a Swift actor hops between them) but the caller serializes them.

## The render server

The `opencaptions-engine` binary, built with the crate's `server` feature (`tiny_http`, `ureq`), so the library the
browser and the apps link does not carry its HTTP stack. Its code is `main.rs` and the modules `http` (routes),
`render` (a job), `ffmpeg` (the probe and the process), `upload` and `progress`. The FFmpeg command itself, with
the encoder per codec and the colour handling, is the library's `encode::plan`, so the npm package runs the same
command over WebAssembly (`oc_encode_plan`).

- **Routes.** `GET /health` (which also reports the engine's render revision), `POST /render` and `POST /subtitles`.
- **Credentials.** `POST /render` takes a presigned read URL for the source and a presigned write URL for the
  output, valid for that render only, so the engine holds no storage credentials. The render worker sends
  `x-engine-token` (`ENGINE_TOKEN`, a credential the two share like the storage keys) and the engine answers 401
  without it; `/health` stays open. It posts progress back, and reads the fonts a transcript's scripts need from
  the API, with a per-job token. The API reaches it through a `RenderBackend` seam (`RENDER_BACKEND`).
- **Checks.** A request is checked before anything is drawn (`SceneInput::check`, shared with the browser and phone
  builds: finite sizes in range, a bounded frame, http(s) addresses only; FFmpeg may open only http(s) too), and an
  empty `ENGINE_TOKEN` is refused at start.
- **Concurrency.** At most `ENGINE_MAX_RENDERS` (4) renders run at once and the rest wait.
- **Pipeline.** Frames are drawn on a thread of their own while the last is written, and only the box the captions
  can ever be in is piped to FFmpeg and laid over the video there (`Scene::overlay_bounds`), a fraction of the
  frame. FFmpeg is killed if the render ends any other way than finishing, and the upload is retried.
