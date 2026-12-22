/*
 * OpenCaptions caption engine, C ABI.
 *
 * The same functions the browser calls through WebAssembly (apps/engine/src/lib.rs).
 * Build: cargo rustc --release --lib --crate-type staticlib --target aarch64-apple-ios
 *
 * Buffers: copy each input into memory from oc_alloc; the call it is passed to
 * takes ownership. Calls that produce bytes leave them in the result buffer
 * (oc_result_ptr / oc_result_len), valid until the next call. State (fonts, the
 * scene) is per process and each call is atomic, so calls may come from any thread
 * (a Swift actor hops between them) but must be serialized: never two at once, and
 * read a result or frame before making the next call.
 *
 * JSON is UTF-8 in the API's shapes: SceneInput is {transcript, style, width,
 * height, caption_offset_ms} with Transcript and StyleConfig as in
 * apps/api/app/models/schemas.py. caption_offset_ms (default 0) shifts every
 * caption time, positive later, clamped at 0.
 * Geometry is little-endian f32 quads (x, y, w, h) in frame pixels.
 */
#ifndef OPENCAPTIONS_ENGINE_H
#define OPENCAPTIONS_ENGINE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

uint8_t *oc_alloc(size_t len);
const uint8_t *oc_result_ptr(void);
size_t oc_result_len(void);

/* Fonts. oc_add_font leaves the family name in the result buffer; 0 if not a font. */
uint32_t oc_add_font(uint8_t *ptr, size_t len);
/* The same for a font that is rank-th (from 0) of the bundled files and may arrive after the others:
 * it is tried in the order its rank gives, as if it had come in its place. */
uint32_t oc_add_font_at(uint8_t *ptr, size_t len, uint32_t rank);
uint32_t oc_has_font(uint8_t *name_ptr, size_t name_len);
uint32_t oc_add_requested_font(uint8_t *name_ptr, size_t name_len, uint8_t *ptr, size_t len);

/* Drawing. A scene is a handle: oc_scene_new lays one out from JSON and returns it, or 0 with the reason
 * in the result buffer, so a preview and an export each hold their own. The scene calls below take
 * it. Fonts are one book for the process. */
uint32_t oc_scene_new(uint8_t *json_ptr, size_t json_len);
void oc_scene_free(uint32_t scene);
/* A look's tile, the sample caption the editors show for a preset or a choice, from JSON {style}:
 * straight-alpha RGBA left in the result buffer. Returns its width (its height is what the bytes make of
 * it), or 0 with the reason. */
uint32_t oc_tile(uint8_t *json_ptr, size_t json_len);
/* Draws the scene's frame at t seconds; 1 if it changed since the last call. */
uint32_t oc_render(uint32_t scene, float t);
/* frame_width x frame_height x 4 bytes of straight-alpha RGBA, valid until the scene is freed. */
const uint8_t *oc_frame_ptr(uint32_t scene);
/* The FFmpeg command that makes a file of the scene, from JSON (source, output, source_options,
 * source_transfer, duration, fps, codec, crf, pro_res_profile, green_screen): leaves {args, frames,
 * band, content_type}. The caller runs FFmpeg with args and pipes `frames` RGBA pictures of `band`
 * (x, y, w, h) cut from each frame drawn at i / fps. */
uint32_t oc_encode_plan(uint32_t scene, uint8_t *json_ptr, size_t json_len);
uint32_t oc_frame_width(uint32_t scene);
uint32_t oc_frame_height(uint32_t scene);
/* The rows top..bottom the last changed frame changed (all of them after a new scene). */
uint32_t oc_changed_top(uint32_t scene);
uint32_t oc_changed_bottom(uint32_t scene);

/* The caption showing at the last rendered time. */
int32_t oc_active_index(uint32_t scene);      /* flat index of the line's first word (word N of it is transcript word index + N), or -1 */
uint32_t oc_active_bounds(uint32_t scene);    /* one quad; 0 when none shows */
uint32_t oc_watermark_rect(uint32_t scene);   /* one quad; 0 without a watermark */
uint32_t oc_active_word_rects(uint32_t scene); /* one quad per word; returns the count */

/* Dragging the caption along one axis: the block's start, middle and end are pulled to the frame's near
 * margin, centre and far margin when within threshold of them. position is where the block is held (a
 * share of the axis) and anchor which part of it that is (0 start, 0.5 middle, 1 end); extent is its length
 * as a share of the axis; size and threshold are in pixels; margin is a share of the axis. Writes two f32 to
 * out: the snapped position, then the line it is on (a share of the axis), or -1 when free. Touches no
 * engine state, so it is safe to call from any thread at any time. */
void oc_snap_axis(float position, float extent, float anchor, float size, float threshold, float margin, float *out);

/* The font families a transcript (JSON) needs that are not bundled (Chinese, Japanese, Korean, other
 * Asian scripts), as a JSON array of Google Fonts names. The host fetches them, registers each with
 * oc_add_requested_font, and names them in the scene's fallback_fonts. 0 on failure. */
uint32_t oc_fallback_fonts(uint8_t *json_ptr, size_t json_len);

/* The bundled script faces (Arabic, Hebrew, Devanagari, Thai) a transcript (JSON) needs, as a JSON
 * array of {file, family}: a host short of room may fetch such a file only when a caption has
 * letters of the script, then register it with oc_add_font_at. Empty input lists them all. 0 on
 * failure. */
uint32_t oc_script_fonts(uint8_t *json_ptr, size_t json_len);

/* Editing: pure functions of a transcript (JSON); 0 on failure with the reason. */
/* Leaves a JSON array of {from, count, start, end, text}; times are as shown, with offset_ms
 * (the caption offset) applied. */
uint32_t oc_caption_lines(uint8_t *json_ptr, size_t json_len, uint32_t words_per_line,
                          int32_t offset_ms);
/* The transcript as a subtitle file, left as a JSON string: format 0 is SubRip, 1 is WebVTT. The cues
 * are the caption lines of oc_caption_lines, with the caption offset applied. */
uint32_t oc_subtitles(uint8_t *json_ptr, size_t json_len, uint32_t words_per_line, int32_t offset_ms,
                      uint32_t format);
/* The transcript with its words replaced by a subtitle file's (SubRip or WebVTT, in UTF-8, UTF-16 or
 * Latin-1), each cue a segment, its words timed across it or by WebVTT's word tags. Leaves the
 * transcript; everything but its words, its duration (the video's length) included, is kept. */
uint32_t oc_import_subtitles(uint8_t *json_ptr, size_t json_len, uint8_t *file_ptr, size_t file_len);
/* The transcript with each segment said another way (a translation): lines is a JSON array with the text of
 * each segment, in the transcript's language, its words timed across the segment by their length. Leaves the transcript. */
uint32_t oc_reword(uint8_t *json_ptr, size_t json_len, uint8_t *lines_ptr, size_t lines_len);
/* The transcript with its words in Japanese, Chinese or Thai regrouped into phrases, whatever the speech
 * model made of them; other languages' words are kept. Leaves the transcript. */
uint32_t oc_rephrase(uint8_t *json_ptr, size_t json_len);
/* A preset as a link: the link that shares one ({name, config}, config a style), left as a JSON string;
 * and the preset a link holds, every value checked against the style's limits, left as {name, config}. */
uint32_t oc_preset_link(uint8_t *json_ptr, size_t json_len);
uint32_t oc_open_preset_link(uint8_t *text_ptr, size_t text_len);
/* Transcription: a transducer model's tokens (a JSON array of {text, start, end, confidence}) as words,
 * each ending no later than the next begins, left as a JSON array. */
uint32_t oc_words_from_tokens(uint8_t *json_ptr, size_t json_len);
/* Transcription: from a JSON request ({models: [{id, languages, recommended_for}], languages, language,
 * preferred, model, remembered}), the languages some model covers with their flags, the language, the models
 * that cover it, the recommended one and the one to use, left as JSON. */
uint32_t oc_transcription_choice(uint8_t *json_ptr, size_t json_len);
/* Words (a JSON array) as a transcript's segments, numbered from 1 and each ending at a sentence's
 * end, left as a JSON array. */
uint32_t oc_segments_from_words(uint8_t *json_ptr, size_t json_len);
/* edge 0 = start, 1 = end. time is as shown (with offset_ms); the edited transcript
 * is left with unshifted times. */
uint32_t oc_retime_word(uint8_t *json_ptr, size_t json_len, uint32_t index, uint32_t edge,
                        float time, int32_t offset_ms);
/* Sets the text of one word, keeping its timing; empty text removes the word, and
 * spaces inside stay (collapsed to one): it is still a single word. Leaves the edited
 * transcript. */
uint32_t oc_set_word(uint8_t *json_ptr, size_t json_len, uint32_t index, uint8_t *text_ptr,
                     size_t text_len);
/* Marks one word to stand out (set larger in every look) when `on` is 1, or clears the mark.
 * Leaves the edited transcript. */
uint32_t oc_emphasize_word(uint8_t *json_ptr, size_t json_len, uint32_t index, uint32_t on);
/* Marks the word that carries each sentence, where one does and none is marked yet. Leaves the transcript. */
uint32_t oc_auto_emphasize(uint8_t *json_ptr, size_t json_len);
/* Replaces `count` words from `index` with one word, timed from the first one's start to the
 * last one's end and keeping the first one's fields. Leaves the edited transcript. */
uint32_t oc_merge_words(uint8_t *json_ptr, size_t json_len, uint32_t index, uint32_t count,
                        uint8_t *text_ptr, size_t text_len);
/* Replaces every run of the words `find` (whatever the punctuation around them, and their case unless
 * match_case is 1) with the words `with`, each keeping the timing and punctuation of the word it stands for; `with` empty removes
 * them. Leaves JSON {transcript, count, at}: the runs replaced, and the flat index of each one's first word
 * in the transcript given. */
uint32_t oc_replace_words(uint8_t *json_ptr, size_t json_len, uint8_t *find_ptr, size_t find_len,
                          uint8_t *with_ptr, size_t with_len, uint32_t match_case);

/* How loud the voice is through a video, for the Pulse look: a meter takes the audio (mono, at
 * sample_rate) in buffers of little-endian f32 samples, then is finished, and freed, for the
 * transcript of the same audio, leaving {"rate", "values"} as JSON for the transcript's
 * `loudness`. */
uint32_t oc_loudness_new(uint32_t sample_rate);
uint32_t oc_loudness_push(uint32_t meter, uint8_t *samples_ptr, size_t samples_len);
uint32_t oc_loudness_finish(uint32_t meter, uint8_t *json_ptr, size_t json_len);

#ifdef __cplusplus
}
#endif

#endif
