---
title: "FAQ"
description: "Short answers about OpenCaptions, including its cost, its privacy, the languages and speech models it supports, how to host it, and how it is licensed."
sidebar:
  order: 6
---

# FAQ

## What is OpenCaptions?

Free, open-source software that adds animated, word-by-word captions to videos. It transcribes the speech
with a model you choose, such as Whisper, Parakeet or Apple Speech, lets you style and correct every
caption, and exports a captioned video or subtitle files. It runs on your iPhone and on your own server.

## Is it free?

The code is free and open source, and hosting the web editor yourself costs nothing but your own hardware.
The iPhone app is free to use, with an optional one-time Pro purchase and no subscription.
See [Free and Pro](./guides/iphone-app.md#free-and-pro).

## Does it upload my videos?

Not unless you choose to. On the iPhone the speech is transcribed on the device, and when you host
OpenCaptions yourself your videos stay on your own server. Neither the app nor your server tracks you or collects
analytics (the website counts its visits with Cloudflare, without cookies). The one
thing a server fetches on its own is a font or a model it does not have yet:
[what the server connects to](./self-hosting/security.md#what-the-server-connects-to-by-itself).

## Which languages does it support?

Whisper transcribes about 100 languages, Parakeet 25 European ones, and Apple Speech covers the languages
iOS offers. On a server and in the `opencaptions` package, Omnilingual ASR takes the languages Whisper
transcribes poorly, such as Hausa, Yoruba or Amharic, out of about 1,600. Captions can be drawn in Latin, Cyrillic, Arabic, Hebrew, Indic, Thai and CJK scripts, and the
interface is available in 19 languages, on the web and in the app. See [Transcription](./guides/transcription.md).

## Can I use it on Windows, Linux or Android?

There is no app for them. On Windows and Linux, run the web editor on your own computer with Docker (the
[quick start](./getting-started/quick-start.md)), or caption a video from the command line with `npx opencaptions` and
FFmpeg (see [Agents and the command line](./guides/agents.md)).

## How do I host it myself?

With Docker: download one file, start it with a single command, and open the editor in your browser. A GPU is
optional and makes transcription faster. See the [quick start](./getting-started/quick-start.md).

## Which formats can I export?

A captioned video as MP4, WebM or ProRes, subtitle files as SRT or VTT, a JSON transcript, or only the
captions, on a green screen or with a transparent background, for your own video editor. See
[Exporting](./guides/exporting.md).

## Which speech model should I use?

Parakeet Ultra, the default on a server, when your language is one of its 25 European ones: it is fast and nearly as
accurate. Whisper Large v3 for the best accuracy across languages, and for every other language. Whisper Small when a smaller download matters more than accuracy. In the iPhone and Mac app, Cohere Transcribe 2 Nano when your language is one of its 14 that Parakeet does not cover, Japanese, Korean and Chinese among them: as accurate as Whisper Large v3 there, and about five times faster. The measurements behind this are in the
[benchmarks](./project/speech-model-benchmarks.md).

## Why are some of my words wrong, or missing?

Speech models make mistakes, most often on names, on quiet or overlapping speech, and on speech over loud music.
Fix a word by double-clicking it in the preview. See [Editing](./guides/editing.md), and for missing words
[Troubleshooting](./self-hosting/troubleshooting.md#transcription).

## How is it different from other caption tools?

It is open source and you can run it yourself, so your videos stay with you and there is no subscription. The
iPhone app works on the device, and the preview is the export: one Rust engine draws the captions in the
browser, on the server and on the phone.

## Is there a free alternative to Submagic, Captions or CapCut's auto captions?

OpenCaptions does the same core job, animated word-by-word captions on a video, for free: the iPhone, iPad and Mac
app saves up to 1080p with a small mark (a one-time Pro purchase removes it, with no subscription), and hosting it
yourself costs nothing but your own hardware, with every look and every size. It does not add emoji or
B-roll, or edit the cut for you, which the hosted tools do. The [comparison](./use-cases/caption-app-alternatives.md)
puts their pricing pages and what each is ahead on side by side.

## Can Claude or another AI assistant caption my video?

Yes, with the `opencaptions` package: it is an MCP server that gives Claude Desktop, Claude Code, Cursor and other
MCP clients the tools to transcribe a video, style it, fix a word and save it, on your computer, with no server and
no account. Ask "caption `reel.mp4` with the Bold look, in French" and it does. On a Mac, Claude Desktop installs it
from one file. See [From Claude and other agents](./guides/agents.md).

## Does it work offline?

The app does, once a speech model is downloaded: transcription and saving happen on the device. A server you host
yourself downloads each model the first time someone uses it, then needs no connection to transcribe and save,
except for the providers that are themselves online: the OpenAI API, or another OpenCaptions server.

## Can I use it from a script or a pipeline?

Yes. The `opencaptions` package captions a video from the command line and from Claude, Cursor and other
agents, on your computer with no server, or on your server: see
[From Claude and other agents](./guides/agents.md). Everything the server does is also an
[HTTP API](./reference/api.md), with API keys.

## Can I translate the captions into another language?

In the iPhone, iPad and Mac app, from version 1.10: **Translate captions** makes a copy of the project with its captions
in another language, on the device. See [Editing](./guides/editing.md#translate-the-captions). The web editor and the
package do not translate, but take subtitles you have translated elsewhere:
[import them](./guides/editing.md#edit-as-text-and-import-subtitles).

## What is the license?

AGPL-3.0. You can use, study, change and share it. If you run a modified version as a service, you must offer
its users the source code. Contributors accept a [CLA](https://github.com/leogaudin/opencaptions/blob/main/CLA.md)
so that the maintainer can also ship the code where the AGPL cannot go, such as the App Store. Third-party
components keep their own licences, see the
[NOTICE](https://github.com/leogaudin/opencaptions/blob/main/NOTICE) file.

## How do I report a bug or a security problem?

Bugs and ideas go to [GitHub issues](https://github.com/leogaudin/opencaptions/issues). A security problem goes
through the [private vulnerability report](https://github.com/leogaudin/opencaptions/blob/main/SECURITY.md).
