---
title: "Speech model benchmarks"
description: "Which speech models OpenCaptions measured, how they compare on accuracy and speed across 13 languages, and why Parakeet Ultra is the default for its 25 languages, with Whisper Large v3 Turbo for the others and Cohere Transcribe 2 Nano in the app."
sidebar:
  order: 4
---

# Speech model benchmarks

These numbers are also data: `apps/api/app/services/speech_model_facts.json` holds each offered model's error
rates, speed, download size, strengths and limits, served with the models by the API (`facts`) and read by the
`opencaptions` package's `speech_models` tool, so an agent can choose a model for a language. A test holds that
file to the tables below: change one, change the other.

The local provider runs Parakeet Ultra (sherpa-onnx), the default for its 25 European languages, and Whisper
(faster-whisper) for every other. This page holds the measurements behind that choice and behind the
transcription settings, so the next model is judged the same way.

Everything ran on **4 vCPU of an Intel Xeon @ 2.3 GHz (with AMX and AVX512-BF16), no GPU, no Apple
hardware**: the case for Docker without a GPU. The models are int8 (ONNX Runtime or CTranslate2), except
Qwen3-ASR, which is bf16 PyTorch and depends on that CPU's instruction set. Two kinds of audio were used:

- **FLEURS**, the public multilingual test set, for accuracy per language.
- **A 10-minute animated short** (dialogue shouted over fights and music, long silences, a sung chant) for
  what a long recording does to a model. Six of its spoken lines were known in advance.

## Accuracy (FLEURS test, 20 clips per language)

Error rate in percent, lower is better: words, except Japanese and Chinese (characters). The
language of each clip is given to the model, so this is recognition alone. Twenty clips is about
four minutes per language: differences under two points are noise.

| Model | en | fr | de | es | it | pt | pl | ru | tr | id | ja | ko | zh |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **Whisper large-v3-turbo** | 5.2 | 7.4 | 3.6 | 1.9 | 2.4 | 4.4 | 6.2 | 5.9 | 8.5 | 8.8 | 3.5 | 12.7 | 7.5 |
| Whisper small | 7.0 | 15.2 | 9.1 | 5.2 | 7.3 | 6.6 | 15.7 | 11.6 | 19.9 | 14.6 | 11.0 | 25.4 | 17.1 |
| Whisper distil-large-v3.5 | 5.5 | | | | | | | | | | | | |
| Parakeet v3 (int8) | 7.0 | 9.0 | 4.7 | 2.3 | 3.9 | 4.2 | 9.5 | 10.3 | | | | | |
| **Parakeet Ultra (int8)**, measured on a Mac (below) | 4.8 | 7.9 | 3.8 | 2.5 | 2.2 | 4.7 | 8.6 | 8.5 | | | | | |
| Cohere Transcribe (int8) | 7.0 | 6.7 | 4.4 | 2.9 | 3.2 | 6.8 | 9.2 | | | | 5.4 | 13.7 | 23.8 |
| Qwen3-ASR 1.7B (bf16, PyTorch) | **3.0** | **4.6** | 3.6 | 2.5 | **1.8** | 4.2 | 14.8 | 5.4 | 11.1 | **5.0** | 3.5 | 14.1 | 7.9 |
| Qwen3-ASR 0.6B (bf16, PyTorch) | 3.9 | 9.0 | 4.9 | 5.2 | 5.7 | 7.1 | 27.4 | 9.5 | 12.7 | 8.8 | 8.0 | 13.7 | 7.8 |
| Qwen3-ASR 0.6B (sherpa-onnx int8 build) | 5.7 | 14.3 | 17.8 | 4.8 | 9.5 | 11.9 | 45.2 | 20.6 | 34.0 | 14.6 | 11.8 | 19.2 | 8.4 |
| Canary 180M flash (int8) | 15.0 | 9.0 | 5.8 | 5.2 | | | | | | | | | |
| Qwen3-ASR 1.7B (MLX 8-bit), on a Mac's GPU (below) | 3.2 | 4.6 | 3.3 | 2.7 | 2.2 | 4.2 | 14.8 | 5.7 | 10.9 | 5.0 | 3.5 | 13.4 | 7.3 |
| **Cohere Transcribe 2 (MLX 8-bit)**, on a Mac's GPU (below) | 3.4 | 3.8 | 2.9 | **1.0** | **1.0** | **2.4** | **3.1** | | | | **1.9** | **9.6** | **5.1** |
| Cohere Transcribe 2 Nano (MLX 8-bit), on a Mac's GPU (below) | 5.5 | 5.9 | 3.3 | 2.5 | 2.0 | 3.6 | 5.8 | | | | 3.3 | 10.7 | 7.8 |
| Omnilingual ASR 1B (int8), on a Mac (below) | 10.5 | 12.8 | 8.7 | 4.4 | 4.3 | 7.1 | 10.2 | 15.4 | 14.9 | 9.8 | 16.6 | 35.1 | 21.0 |
| Omnilingual ASR 300M (int8), on a Mac (below) | 18.6 | 19.9 | 16.9 | 10.9 | 11.2 | 15.7 | 25.5 | 32.9 | 28.9 | 18.1 | 18.9 | 39.5 | 21.7 |

Whisper large-v3-turbo is the most accurate on most languages. The exception is Qwen3-ASR 1.7B,
which beats it on English (3.0 against 5.2), French (4.6 against 7.4) and Indonesian (5.0 against
8.8), is level on German, Italian, Portuguese, Russian and Japanese, and is worse on Polish (14.8
against 6.2), Turkish and Korean; Cohere is level with Whisper on French. Parakeet makes 1.2 to 1.8
times Whisper's errors on the languages it covers (Portuguese is level); the leaderboard figures put
them level, which these int8 builds do not reproduce. Parakeet covers 25 European languages, not
Turkish, Indonesian, Japanese, Korean or Chinese.

### Parakeet Ultra against v3 and Turbo, in one session

Ultra is Moondream's v3 trained further, for the same 25 languages (CC-BY-4.0). The sherpa-onnx int8 build
the server runs is `leogaudin/sherpa-onnx-nemo-parakeet-ultra-int8`, made by `scripts/asr-bench/export_ultra.py`
(Ultra's weights renamed into NVIDIA's v3, the vocabulary checked equal, then sherpa-onnx's own export and int8
quantisation). The three models ran together with the same harness and the same clips, on an **Apple-silicon Mac,
4 threads**, not the Xeon above: read the speed as a ranking. Error rate in percent, 20 clips per language.

| Model | en | fr | de | es | it | pt | pl | ru | mean | Speed |
|---|---|---|---|---|---|---|---|---|---|---|
| Parakeet v3 (int8) | 7.7 | 8.7 | 5.3 | 3.3 | 3.2 | 4.7 | 10.5 | 9.5 | 6.6 | 24.4x |
| **Parakeet Ultra (int8)** | 4.8 | 7.9 | 3.8 | 2.5 | 2.2 | 4.7 | 8.6 | 8.5 | 5.4 | 22.6x |
| Whisper large-v3-turbo (int8) | 5.7 | 8.3 | 3.6 | 1.9 | 2.2 | 4.2 | 6.2 | 6.4 | 4.8 | 2.0x |

Ultra is better than v3 on seven of eight languages and level on Portuguese, at the same speed and memory (the
process peaked near 3 GB), and 11 times faster than Turbo here. It is still behind Turbo on Spanish, Portuguese,
Polish and Russian (by 0.5 to 2.4 points; Polish and Russian are the clear ones) and ahead of it on English
and French. Twenty clips: differences under two points are noise.
Not run: the whole film (its reference lines are not in the repository), so "lines found" and empty stretches for
Ultra are unknown, as are noisy speech and the Xeon's speed.

Three existing Hugging Face copies of Ultra in the sherpa-onnx layout were compared with this export: all three
have byte-identical decoder and joiner files, two have the encoder's weights and graph bit-identical to it, and one
has different encoder weights. They are unpinned repositories of private people; the server uses its own repository, at
a pinned commit.

## Speed and memory (CPU)

Seconds of audio per second of decoding, on slices of the short film (225 s), models loaded from
a warm disk, via sherpa-onnx unless noted.

| Model | Speed | Peak RAM |
|---|---|---|
| SenseVoice small | 35x | 0.5 GB |
| Moonshine base (English) | 28x | 0.5 GB |
| Parakeet v3 | 15.5x | 1.2 GB |
| Canary 180M flash | 12x | 0.6 GB |
| Whisper distil-large-v3.5 | 5.4x | 2.1 GB |
| Whisper small | 4.8x | 1.1 GB |
| Whisper large-v3-turbo | 4.7x (CTranslate2: 4.2x on the whole film) | 2.2 GB |
| Whisper large-v3 | 0.4x | 4.3 GB |
| Qwen3-ASR 0.6B (sherpa int8 build) | 4x | 3.5 GB |
| Cohere Transcribe | 2x | 3.7 GB |

Qwen3-ASR in bf16 under PyTorch is in its own section below: its speed depends on the CPU.

On the whole film through the provider, Parakeet took 58 s against Whisper's 150 s (2.6x
faster, language identification included).

Language identification (Whisper base, three 30 s windows spread through the recording) named
the language correctly for all 13 FLEURS languages, 0.91 to 1.00 sure; it decides whether Parakeet
or Whisper gets a recording when the language was not chosen.

## Long recordings: what Whisper skips

On the short film, six known spoken lines were missing from faster-whisper's output. One setting changed
at a time, large-v3-turbo:

| Setting | Lines found (of 6) | Speed |
|---|---|---|
| Voice filter on, threshold 0.5 | 1 | 8.0x |
| Voice filter on, threshold 0.3 to 0.1, longer padding | 3 to 4 | 5.7 to 10.9x |
| Voice detection spans, then Whisper on each | 3 | 3.6x |
| **Voice filter off** | **6** | 4.3x |
| **Voice filter off + hallucination guard (the default)** | **6** | 4.2x |

The voice filter (Silero) takes shouting and speech over a loud music bed for non-speech, and what it
drops is never decoded, whatever the threshold. So it is not used. Decoding everything costs about
twice the CPU on this clip (less on talking-head recordings with long silences). Beam 5 stays: greedy decoding triggers more
temperature fallbacks and was slower (2.8x against 4.2x), with repeated words.

Parakeet, given the same audio in 20 s windows, found four of the six lines. A window that comes back
empty though it is not quiet is decoded again in halves (`chunking.py`).

### Stretches Whisper still leaves empty

With the filter off, Whisper still prints nothing for 19 stretches of over 4 s (297 s in all) on the
film. It is not a token limit (the busiest window used 137 of its 448 tokens) and not a threshold: with
the hallucination, no-speech, log-probability and compression-ratio checks all off, the same stretches stay
empty. It is how faster-whisper's long-form loop moves on: when a 30 s window's output ends in a single
timestamp ("no speech after the last timestamp"), it advances the whole window, so audio the model judged
not to be speech after that point is never decoded.

### The second look (tried on the server, not kept)

The server's second look decoded each long empty stretch that is not quiet again
alone, twice with the window shifted 0.9 s, and keeps only the words both readings give within 1.5 s.
Invented text differs between the two readings; speech comes out of both. Listening to the film's 18 long
empty stretches gave the reference (12 held real words or interjections, 5 held nothing):

| Reading | Real words | Fake words |
|---|---|---|
| Whisper, first window | 32 | 28 |
| Whisper, either window | 55 | 51 |
| Whisper, only words both windows give (the rule) | 12 | 1 |
| Qwen3-ASR 1.7B | 29 | 40 |
| Parakeet v3 | 2 | 6 |

It was removed from the server because of what it costs and what it cannot do (the phone keeps its own):

- **Cost.** The film went from 188 s to 976 s (3.4x to 0.6x real time): Whisper's temperature fallback
  retries hard over music and noise, 15 to 20 s per stretch.
- **No cheap version.** Without the fallback the decode loops ("Oh my God" over and over) and both readings
  loop identically, so the agreement test passes them.
- **It reads what Whisper reads.** Some stretches hold words only Qwen or Parakeet hear.
- **It loses interjections** ("Oh", "Ah") that Whisper reads in only one window.
- Word confidence does not separate real from invented text (real 0.03 to 0.92, invented 0.16 to 0.74).
- Whisper is not reproducible on this content: two runs of the same first pass differ by about 170 of 734
  words, because the fallback samples above temperature 0.

## Qwen3-ASR 1.7B and 0.6B (PyTorch, bf16)

The most accurate model on English, French and Indonesian, with the most caveats. Weights 3.8 GB (1.7B)
and 1.5 GB (0.6B); `scripts/asr-bench/qwen3.py`.

- **Dialogue gaps: none.** The whole film in 20 s windows, no voice filter: 6 of 6 lines, none empty.
- **The sherpa-onnx int8 build is not the model.** The 0.6B in bf16 makes 4.9% on German, 27.4% on Polish
  and 12.7% on Turkish, against 17.8, 45.2 and 34.0 as int8. A community mixed int8/FP32 export of the
  1.7B runs without PyTorch at 1.6 to 1.9x but makes 1.3 to 2 times the errors of bf16, and its 512-token
  context cuts a long clip short.
- **It can loop.** On 3 of 40 windows (screams) the decoder ran to its 500-token limit, 71 to 75 s each.
  A token cap of 8 per second of audio bounds a loop to 28 s; `no_repeat_ngram_size=3` ends it in 2 to 4 s
  but forbids real repetition ("no, no, no").
- **No timestamps.** Alignment is a second model, Qwen3-ForcedAligner-0.6B (1.8 GB), for 11 languages (not
  Polish, Turkish or Indonesian, where Qwen gains most). Against Whisper's word times the median difference
  is 0.07 s and the 90th percentile 0.54 s, but the first word after non-speech is put at the window's
  start, seconds early.
- **Its speed depends on the CPU.** bf16 is fast only with AMX or AVX512-BF16 (English, same clips,
  `ONEDNN_MAX_CPU_ISA` capping what oneDNN may use):

| CPU instruction set | Qwen3-ASR 1.7B (bf16) | Whisper turbo (int8) |
|---|---|---|
| AMX and AVX-512 (this machine) | 2.2x | 2.55x |
| AVX-512, no AMX | 1.2x | 2.1x |
| AVX2 only | 0.6x, slower than real time | 2.1x |

- **Size.** 6.0 GB (1.7B) and 3.3 GB (0.6B) in bf16, before the aligner. PyPI's torch wheel pulls the CUDA
  libraries (5.4 GB for the environment); the CPU-only wheel comes from PyTorch's own index.

### On a Mac's GPU (MLX)

MLX runs the model on an Apple-silicon Mac's GPU, where the CPU's instruction set does not matter
(`scripts/asr-bench/qwen3_mlx.py`, with mlx-qwen3-asr, a reimplementation of the official model under Apache 2.0,
and mlx-community's quantised weights). Measured on an **M1 with 8 GB**, 2026-12-04:

- **8-bit keeps the model's accuracy**, unlike the sherpa-onnx int8 build: within noise of bf16 on every language
  (row in the table above; English 3.2 against 3.0, Polish 14.8 against 14.8).
- **5.9x real time** on the M1's GPU, against 2.0x for Whisper Turbo (int8, faster-whisper) on the same Mac's CPU;
  the app's Whisper runs on the Neural Engine through WhisperKit, which this does not compare. The weights are
  2.3 GB on disk, and the aligner 1.7 GB more.
- **The aligner keeps the first-word defect.** Qwen3-ForcedAligner-0.6B, given each clip's own text (`timing.py`'s
  method, below), puts words within 0.04 to 0.10 s of Whisper's at the median (0.18 to 0.38 s at the 90th
  percentile), closer than Omnilingual. But with 3 s before the speech, the first word lands 3 to 5 s early (at the
  start of the gap) in 8 of 50 clips after silence and 9 of 50 after noise under a chord: Italian 7 of 10 after
  silence, English 4 of 10 after noise, German and Spanish never. A caption that appears seconds before its word is
  said rules it out as it is; it would need the speech's onset found (a voice detector) and each stretch trimmed to
  it before aligning. Running both models on the M1 needs the aligner alone at a time, with MLX's buffer cache off.

**Not offered yet.** It beats Whisper by 2 to 3 points of error on English and French, which does not
outweigh the sync defect, the 6 to 9 GB, the CPU dependence and the extra dependencies for most
self-hosters. Shipping it would take an optional engine listed only on a CPU with AMX or AVX512-BF16 (or a
GPU), the token cap and loop retry, the aligner with the first-word defect handled, and a decision for the
languages the aligner lacks.

### Cohere Transcribe 2 and Nano, on a Mac's GPU (MLX)

Cohere's second version (released 2026-12-07, Apache 2.0, not gated) comes as a 2B and a 450M Nano, both in 14
languages: ar, de, el, en, es, fr, it, ja, ko, nl, pl, pt, vi, zh (not ru, tr or id of the table above). Unlike the
first version, both detect the language and time each word themselves, with two small heads on the encoder (no
separate aligner). Measured with `scripts/asr-bench/cohere2_mlx.py` (mlx-audio at the commit that added it, and
mlx-community's 8-bit weights, 2.4 GB and 0.55 GB on disk) on an **M1 with 8 GB**, 2026-12-09, verbatim transcripts,
language given:

- **The 2B is the most accurate model measured here** on the ten languages it shares with the table: under
  Whisper Turbo on every one (English 3.4 against 5.2, French 3.8 against 7.4, Polish 3.1 against 6.2, Chinese
  5.1 against 7.5), and under Qwen3-ASR 1.7B everywhere but English and French. **The Nano** is level with
  Whisper Turbo on English and German and under it on the other eight (French 5.9, Polish 5.8, Japanese 3.3).
- **Speed:** the Nano **28x** real time on the M1's GPU, the 2B **10.8x**, against 2.0x for Whisper Turbo on the same
  Mac's CPU (Qwen3 1.7B 8-bit: 5.9x). Each loaded alone; the 2B loads in 45 s from a cold cache.
- **Word times are as close to Whisper's as any model measured**, the same for both sizes: on 10 clips of English,
  French, German, Spanish and Italian, 82 to 99% of the words matched, word starts within 0.04 to 0.06 s of
  Whisper's at the median and 0.20 to 0.38 s at the 90th percentile. After 3 s of silence the model's own first
  word moves by the 3 s (within 0.07 s) in 49 of 50 clips; the fiftieth (Italian) moved 4 s off on both sizes,
  so the first-word defect is rare, not absent, and a voice detector trimming silence would cover it.

**The Nano is offered in the iPhone and Mac app** (below, On the phone), through FluidAudio, which the app already
uses for Parakeet, with its word times. **Not on the server or in the npm package yet**: both run their models
through sherpa-onnx, which has no Transcribe 2 export ([k2-fsa/sherpa-onnx#4418](https://github.com/k2-fsa/sherpa-onnx/issues/4418));
the other runtimes, transformers (PyTorch) or a GGUF build, would be a second inference stack in the image. Without
Russian, Turkish or Indonesian it can only be the model for its 14 languages, with Whisper for the rest.

## Languages Whisper does not serve: Omnilingual ASR

Meta's [Omnilingual ASR](https://huggingface.co/facebook/omniASR-CTC-1B) (CTC, Apache 2.0, 1,600+
languages) has sherpa-onnx int8 builds. FLEURS, 15 clips per language, error % as WER (CER):

| Language | Whisper turbo | Omnilingual 1B int8 |
|---|---|---|
| Swahili | 29.3 (8.8) | **11.9 (3.0)** |
| Hausa | 98.9 (38.4) | **23.0 (5.3)** |
| Tamil | 76.2 (29.4) | **37.9 (10.3)** |
| Yoruba | 96.3 (41.1) | **52.0 (16.3)** |
| Amharic | 118.8 (97.2) | **58.3 (12.3)** |
| Speed | 0.6 to 3.6x | 4.3x |

The 1B loads in 7 s, peaks at 1.3 GB, needs no language, gives a time per character, and writes lowercase
text with no punctuation, so captions from it are cut at pauses and length, not at sentence ends. On the
languages Whisper does well it loses by about a factor of two (German 8.7 against 3.6, English 10.5 against
5.2), so it is for the languages Whisper cannot do, never a general default. The server and the npm package
offer it as such (below, What was chosen): segments end at pauses (`tokens::segments`, mirrored by `sherpa.py`),
a character lasts until the next one starts (`sherpa.spans`), and the person picks it.

### The 300M, speed and word times (an M1 Mac, 4 threads)

The 300M (the first release; its v2 has no int8 build) is the size a phone or the npm package could carry. It makes
1.5 to 2.5 times the 1B's errors on the 13 main languages (the table at the top), and on the long tail, WER:

| Language | Whisper turbo | Omnilingual 1B | Omnilingual 300M |
|---|---|---|---|
| Swahili | 29.3 | **11.9** | 20.7 |
| Hausa | 98.9 | **23.0** | 31.5 |
| Tamil | 76.2 | **37.9** | 52.0 |

Yoruba and Amharic were not run for the 300M (the FLEURS download stalled). Speed on the M1: the 300M **10x** real
time at 1.1 GB, the 1B **4.5x** at 1.8 GB.

**Its word times are good enough for captions.** `scripts/asr-bench/timing.py` matches each model's words to Whisper
Turbo's (the times the captions use today) on 10 clips of English, French, German, Spanish and Italian: 76 to 96% of
the words matched, word starts within 0.08 to 0.12 s of Whisper's at the median and 0.25 to 0.39 s at the 90th
percentile, the same for both sizes. Put after 3 s of silence, the first word moves by exactly 3 s (within 0.08 s):
a CTC model has no early first word. (Against Whisper the first word after silence differs by 0.3 to 0.6 s, which is
Whisper's own first word being early: the model's moves by the 3 s.)

## Other models

Judged from model cards and the Open ASR Leaderboard (May 2026, [arXiv 2510.06961](https://arxiv.org/html/2510.06961v4)),
not measured here:

- **Granite Speech 4.1 2B** (IBM, Apache 2.0): top of the leaderboard (5.33%), but six languages and no word
  times in the base model.
- **Cohere Transcribe** (2B, 14 languages): gated, no timestamps or language detection. Measured only as an
  int8 build, which was no better than Whisper (2.7 GB, 2x real time). Its successor, Transcribe 2, is measured above.
- **Canary-Qwen 2.5B**: English only.
- **Canary-1B-v2** (25 European languages): the one community int8 export tried gave German 4.0 and French
  5.9 but English 38.6 and Spanish 52.4, so it is broken for some languages; an official export is needed.
- **Voxtral Mini 4B Realtime** (13 languages, streaming): 4B in bf16, so on-device depends on a quantized build.

## Quantization

Fewer bits per weight means smaller files and, because decoding mostly waits on memory, faster decoding; the
price is rounding error, which depends on the model more than on the format.

| Format | Bytes per parameter | Large-v3-turbo (0.81B) | Where it runs |
|---|---|---|---|
| float32 | 4 | 3.2 GB | Everywhere; the reference |
| float16 / bfloat16 | 2 | 1.6 GB | GPUs and the Neural Engine; on a CPU only with AMX or AVX512-BF16 |
| int8, weights | 1 | 0.8 GB | CPU (the main route) and GPU |
| 4-bit (GGUF Q4_K_M, palettization) | 0.5 | 0.4 GB | llama.cpp on CPU and Metal; Core ML on the Neural Engine |

Whisper (an encoder-decoder) takes int8 well. Qwen3-ASR (a language-model decoder) does not: plain int8
made the decoder repeat itself. Measure each model before trusting a build.

## What was chosen

- **Default: Parakeet Ultra** for its 25 languages; for every other, a person chooses Whisper large-v3-turbo
  (the router identifies the language and refuses a model that does not cover it). Ultra is within about a point of
  Turbo on the languages measured and about 11 times faster on a CPU; Turbo is the most accurate or level on most
  languages measured, 99 languages, 1.6 GB, and its speed does not depend on the CPU. Whisper: voice filter off,
  hallucination guard on, beam 5. On the whole film Ultra's speed (measured with v3, which it matches) was 2.6x
  Turbo's through the provider, at half the memory. A recording in another language is refused, and the person
  chooses Whisper.
- **On a GPU**, where Whisper is the fast one and Parakeet still runs on the CPU, a self-hoster sets
  `DEFAULT_MODEL=large-v3-turbo`.
- **Whisper Small stays listed** for its smaller download (0.5 GB against 1.6): on a CPU it is no faster than
  Turbo (4.8x against 4.7x) and makes 1.3 to 3 times its errors.
- **Omnilingual ASR 1B is offered** on the server and in the npm package (not the app yet), for the languages
  Whisper cannot do: its word times measure well (above). It needs no language, so the server identifies one
  only to name the transcript's, and never refuses a recording; its segments end at pauses, having no
  punctuation. The 300M is the phone's size, at a clear cost in accuracy.
- **Not offered, on the Mac either, until the first word is fixed:** Qwen3-ASR 1.7B through MLX, 8-bit, is level
  with Whisper Turbo or better on 11 of 13 languages (clearly worse on Polish and Turkish) at 3x the speed Turbo has
  on the same M1's CPU (the app's Whisper runs on the Neural Engine instead, not compared here), but its aligner puts
  the first word after a pause seconds early in about one clip in six (above).
- **Cohere Transcribe 2 Nano is offered in the app** (iPhone, iPad and Mac), for its 14 languages: Whisper Large
  v3's accuracy or better at about five times its speed there, level with Parakeet Ultra in the European ones (On
  the phone, below). Not on the server or in the npm package until sherpa-onnx can run it.
- **Not offered:** Qwen3-ASR (above), Cohere Transcribe (the first version), Canary 180M and SenseVoice (too inaccurate),
  Moonshine (English only).

## On the phone

### Measured through the app (an M1 Mac, 2026-12-09)

`scripts/asr-bench/phone.py` gives the clips of the accuracy table to the app's own `LocalTranscriber` (the Swift
test `PhoneBenchmarkTests`), so these are the phone's code, its engines and its word-time mapping, run on a Mac's
Neural Engine; an iPhone's speed is not measured. 20 clips per language, error %, lower is better:

| Model (app) | en | fr | de | es | it | pt | pl | ja | ko | zh | Speed |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **Cohere Transcribe 2 Nano** (FluidAudio) | 5.5 | 6.1 | 3.1 | 2.5 | 2.4 | **3.6** | **5.5** | **3.3** | **10.7** | **7.9** | 17.9x |
| Parakeet Ultra (FluidAudio) | **4.5** | **5.6** | 3.3 | **2.1** | 2.4 | 4.2 | 8.3 | | | | **29.0x** |
| Whisper Large v3 (WhisperKit) | 5.2 | 8.3 | 3.8 | 2.3 | **2.2** | 4.2 | 8.0 | 3.5 | 13.4 | 8.1 | 3.4x |
| Apple Speech (macOS 27, 2026-12-23) | 7.3 | 6.6 | 4.2 | 3.5 | 3.7 | 8.9 | | 5.7 | 14.1 | 8.4 | not measured |

- **The Nano is Whisper Large v3's accuracy or better at about five times its speed**, in 585 MB against 627, and
  level with Parakeet Ultra in the European languages (all within the two points of noise, except Polish). Its
  place is the languages Parakeet does not cover: Japanese, Korean and Chinese, and Arabic and Vietnamese (not
  measured), where Whisper was the only choice. Parakeet Ultra stays the default.
- **Apple Speech is good enough to start with**: about one to three points behind the best model in most languages,
  five in Portuguese, with no download of ours. The app uses it until a model has been downloaded. It has no Polish,
  Russian, Turkish or Indonesian. Its words start 0.06 to 0.16 s from the reference at the median, in the five
  languages timed. The Mac was busy with other work, so its speed was not measured.
- **Word times** are as close to Whisper's as Parakeet's: starts within 0.04 to 0.06 s of the reference at the median,
  and after 3 s of silence the first word moves by the 3 s in 49 of 50 clips (one Italian clip 4 s off, as in MLX).
  WhisperKit's Large v3 put the first word after silence over 0.5 s off in 4 of 10 German clips.
- **What its timing head does not time is put back.** FluidAudio's word times leave out what the head has no label
  for: punctuation, and in Chinese and Japanese the rarer characters (钙, 桥, 敵), which are in its text. Taken as
  they were, Chinese read 19.6 and Japanese 5.7; with the untimed text kept next to its neighbours
  (`CohereTranscriber.withUntimedText`), 7.9 and 3.3, as in MLX.
- FluidAudio is pinned to a commit after 0.18.6: the release has no Transcribe 2 word times, and the commit also
  fixes Neural Engines that decoded the 2.0 models into garbage (FluidAudio #1242).

The rest of this section is not measured here: written from FluidAudio's own benchmarks and its source. The phone offers two Parakeet
builds from Moondream, both trained from v3 (same 25 languages and vocabulary, CC-BY-4.0), through FluidAudio
on the Neural Engine. FluidAudio's figures, which are not ours:

| | v3 (before) | Ultra | Redux |
|---|---|---|---|
| What | NVIDIA's model | v3 trained further at full precision | v3 with a ternary encoder |
| Download | 480 MB | 632 MB | 220 MB |
| Librispeech clean / other (WER %) | 2.27 / 4.12 | 2.13 / 3.81 | 2.71 / 5.12 |
| FLEURS, mean of 24 languages (WER %) | 14.81 | 11.67 | 13.06 |
| Speed on the Neural Engine (test-clean) | 128.6x | 126.7x | 83.9x |

Ultra replaced v3 on the phone and on the server: more accurate on every FLEURS language FluidAudio lists, at the same speed.
Redux is the small download. Moondream's own table has it degrade in noise (MUSAN 6.72 to 9.04) and on some
languages (French 7.71 against 4.81), which is why it is the small option and not the recommendation. It
needs iOS 18, and its first load compiles it for the Neural Engine for several minutes (the screen says so;
the system keeps the result). The server runs Ultra too (above).

Redux is on the phone only. Moondream's own runtime for it (`photon`, the `moondream` package) depends on
`kestrel-kernels`, which is under a proprietary licence that grants no rights without a written agreement with
M87 Labs, and its client reads an API key and sends telemetry. That cannot go into an AGPL image that people
host themselves, so it is not evaluated further, and its kernels are not to be inspected or worked around.

Apple's `SpeechTranscriber` (iOS 26) is offered as a proof of concept: its results can lack time ranges, so
the app spreads a result's words over the time it has and logs how many got a time of their own. Neither
Redux nor Apple's transcriber is in the app-path table above yet, so neither is recommended for any language.

## Not measured

GPU speed (the leaderboard puts Parakeet far ahead, 1719x against 111 to 176x for Whisper, and says nothing
about accuracy on this content), the Neural Engine and iPhone speed and load time, Granite Speech, Voxtral,
Canary 1B, Qwen3-ASR through llama.cpp, and noisy or accented speech beyond the one film, for every model.

## Reproducing

```sh
uv run scripts/asr-bench/fleurs.py large-v3-turbo,small all 20   # a faster-whisper size
uv run scripts/asr-bench/fleurs.py parakeet,qwen3-0.6b,cohere en,fr,de 20   # the sherpa-onnx int8 builds
uv run scripts/asr-bench/export_ultra.py OUT   # Parakeet Ultra as sherpa-onnx int8 files (NeMo, 16 GB of RAM is comfortable)
uv run scripts/asr-bench/fleurs.py parakeet-ultra en,fr,de 20 --local parakeet-ultra=OUT   # a build not uploaded yet
uv run scripts/asr-bench/qwen3.py 1.7b en,fr,id 20                          # PyTorch bf16; 0.6b too, --no-hint
ONEDNN_MAX_CPU_ISA=AVX2 uv run scripts/asr-bench/qwen3.py 1.7b en 4         # a CPU without AVX-512 or AMX
uv run scripts/asr-bench/longtail.py                                           # Whisper against Omnilingual, 5 languages
uv run scripts/asr-bench/cohere2_mlx.py accuracy mlx-community/cohere-transcribe-2.0-nano-8bit     # on a Mac; the 2B: cohere-transcribe-2.0-8bit
uv run scripts/asr-bench/cohere2_mlx.py timing mlx-community/cohere-transcribe-2.0-nano-8bit en,fr,de,es,it 10
uv run scripts/asr-bench/phone.py export DIR   # then, in apps/ios/OpenCaptionsKit (macOS):
OC_BENCH_DIR=DIR OC_BENCH_MODEL=cohere-transcribe-2-nano swift test --filter PhoneBenchmark
uv run scripts/asr-bench/phone.py score DIR cohere-transcribe-2-nano   # also parakeet-ultra, large-v3-turbo, …
uv run scripts/asr-bench/fleurs.py omnilingual-300m,omnilingual-1b all 20 --threads 4   # Omnilingual, both sizes
uv run scripts/asr-bench/timing.py whisper en,fr,de,es,it 10                   # Whisper's word times, the reference
uv run scripts/asr-bench/timing.py omnilingual-1b en,fr,de,es,it 10            # a model's word times against them
uv run scripts/asr-bench/qwen3_mlx.py accuracy mlx-community/Qwen3-ASR-1.7B-8bit   # an Apple-silicon Mac's GPU
uv run scripts/asr-bench/qwen3_mlx.py timing Qwen/Qwen3-ForcedAligner-0.6B en,fr,de,es,it 10 --gap noise   # the aligner
```

One engine per process if the memory column matters: the peak is the process's.
