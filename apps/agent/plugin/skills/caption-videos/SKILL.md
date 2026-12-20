---
name: caption-videos
description: Add animated word-by-word captions or subtitles to a video with OpenCaptions. Use when the user asks to caption, subtitle or transcribe a video, a reel or a short, or wants a captions layer for Remotion or a video editor.
---

# Captioning videos with OpenCaptions

The `opencaptions` MCP tools caption videos on the user's computer, or on their own OpenCaptions
server when `OPENCAPTIONS_KEY` is set. The video and the captioned file stay on their machine (and
server).

## The usual path

1. When the video is not in English, or the user cares about accuracy, call `speech_models` with its
   language: it judges the models that can run here by what was measured in that language, and
   suggests one with why. Tell the user if the best one is weak in their language.
2. `caption_video` with the file's path, a `look`, the `language` when it is known, and the suggested
   `model`. It saves
   `<name>.captioned.mp4` next to the source and returns a `project_id`. A direct link works only
   with a server; on the computer, download the video first.
3. If it returns a ticket instead, the server is still working: call `check_progress` with it until
   it says where the file was saved.
4. Tell the user where the file is.

On the computer, the first call downloads the speech model (about 700 MB), and FFmpeg must be
installed: if a tool says it is missing, tell the user how to install it rather than working around
it. On the computer, Parakeet Ultra covers 25 European languages and Omnilingual ASR (about 1 GB more)
the rest, less accurately than Whisper does where Whisper is good: for those languages a server with
Whisper is better, which `speech_models` shows.

## Getting it right

- Pick the look from what the user asked for (`list_looks`); with no preference, leave it out.
- Names, brands and jargon are where transcription slips. When they matter, read `get_transcript`,
  fix the words with `fix_words`, then `save_video`. Two words heard for one ("fun guys" for "fungi")
  are joined with `count`, so the word keeps the time both were spoken. A name heard wrong every time
  it is said is put right in one call with `replace_words`, which also removes a filler word everywhere.
- To make a few key words stand out ("emphasize the numbers", "make the punchline pop"), mark them with
  `fix_words` and `emphasis: true`: each is set larger than its line, in every look. Keep it to a word or
  two a line, or nothing stands out.
- When the user wants to keep a style for later videos, `save_preset` it; a saved preset's name works as `look`.
- For a change of style ("higher up", "yellow", "bigger"), use `set_style` with only the settings
  that change (`describe_style` lists them), then `save_video`. `position_y` is 0 at the top and 1
  at the bottom.
- For Remotion, After Effects or another editor, `transparent` saves the captions alone with their
  transparency (MOV or WebM), which keeps soft shadows and glows; `captions_only` saves them over green
  with no sound, to key out; `format: "mov"` keeps the edges sharp.
- `export_subtitles` writes SRT or VTT for platforms that take a subtitle file.

## When it fails

- "OPENCAPTIONS_KEY is not set" or "refused the key": the user creates an API key on their
  server's Account page and sets `OPENCAPTIONS_KEY` (and `OPENCAPTIONS_URL` if the server is not at
  http://localhost:5173), then restarts Claude Code.
- "Cannot reach OpenCaptions": the server is not running. It starts with `docker compose up -d` in
  the folder holding its `docker-compose.yml` (https://docs.opencaptions.app/getting-started/quick-start/).
