---
title: "Add animated captions to a video on a Mac, with no upload"
description: "Make word-by-word animated captions on your Mac with OpenCaptions: the speech model runs on the Mac, the video is never uploaded, there is no account, and the free app saves up to 1080p."
sidebar:
  order: 6
---

# Add animated captions to a video on a Mac, with no upload

OpenCaptions is on the Mac App Store: the same app as on the iPhone and the iPad, laid out for a large window. It adds
animated, word-by-word captions to a video, and the speech model runs on the Mac, so the video is never uploaded,
there is no account, and it works without a connection once a model is downloaded. It needs a Mac with Apple silicon
and macOS 15 or later.

## In five steps

1. **Add a video.** Drag it from Finder onto the window, use **File → Import Video…** (⌘O), or pick it from Photos.
2. **Transcribe.** Choose a speech model and the language. The first use of a model downloads it, and the first
   transcription is slower while the model is prepared for this Mac; after that it loads in seconds.
3. **Fix the words.** Double-click a word to correct it. Names and jargon are the usual misses.
4. **Pick a look.** The free app has Bold, Purple Punch, Rays, Karaoke and Plain, and Pro adds the other thirty-five.
   Drag the caption to move it (it snaps to the centre lines and the margins), and pinch on the trackpad to change its
   size.
5. **Save…** asks where to put the captioned video (⌘E opens the save options). It is H.264, or 10-bit HEVC when the
   original is HDR, and HDR stays HDR.

The video and the style controls sit side by side with the timeline under them, the Space bar plays and pauses, and
your work is saved by itself as you go.

## Several videos in one go

From version 1.10, with Pro: choose several videos in the import panel (⌘-click, or ⇧-click for a run of them), or drop them on
the window together. Pick the language and the look once, then a folder, and the Mac transcribes and saves them one after
the other. One that fails says why and does not stop the rest. Each is kept as a project too, so you can fix a word and
save that video again.

## What is free

The free app has everything needed to caption a video and save it up to 1080p at 30 frames per second, with a small mark
in the corner. **Pro** is one purchase, with no subscription: it removes the mark and adds 4K, 60 fps, HDR, every
caption style and, from version 1.10, several videos in one go, and one purchase covers the Mac, the iPhone and the iPad. All the code is open source, and a build you
make yourself has everything unlocked.

## Which speech model

| Choose | When |
|---|---|
| **Parakeet Ultra** (the default) | Fast, for 25 European languages. |
| **Cohere Transcribe 2 Nano** | Whisper Large v3's accuracy at about five times its speed, in 14 languages, Japanese, Korean and Chinese among them. |
| **Whisper Large v3** | The best all-round accuracy, for about 100 languages. |
| **Apple Speech** | Nothing to download, on macOS 26 and later. |

The [speech model benchmarks](../project/speech-model-benchmarks.md) show how they compare in 13 languages.

## From Claude on the Mac

If you would rather ask than click, the [`opencaptions` package](../guides/agents.md) gives Claude Desktop, Claude
Code and other MCP clients the tools to caption a video on the Mac: "caption `reel.mp4` with the Bold look, in
French". Claude Desktop installs it from one file. It uses the same caption engine, so the captions look the same.

## Limits

The Mac app needs Apple silicon: there is no version for Intel Macs, where
[hosting OpenCaptions yourself](./self-hosted-alternative.md) with Docker is the way. It transcribes speech, styles
it and, from version 1.10, translates it, with no automatic emoji or B-roll; if you need those, a hosted tool is the better fit (see the
[comparison](./caption-app-alternatives.md)).

## More

- [The iPhone, iPad and Mac app](../guides/iphone-app.md), in full.
- [Get it on the Mac App Store](https://apps.apple.com/app/id6820548922).
- [Add captions on an iPhone](./add-captions-on-iphone.md).
