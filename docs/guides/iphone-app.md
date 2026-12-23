---
title: "The iPhone, iPad and Mac app"
description: "Caption a video on your iPhone, iPad or Mac with OpenCaptions, with on-device speech models, no account and no upload, or send the audio to your own server."
sidebar:
  order: 5
---

# The iPhone, iPad and Mac app

The app does everything the web editor does, on the phone: transcribe, style, fix words, retime, and
save a captioned video. There is no account and no server, and nothing is uploaded. It needs
**iOS 18** or later and works on iPhone and iPad.

:::note[Availability]
[Get it on the App Store](https://apps.apple.com/app/id6820548922), for iPhone, iPad and Mac: Pro bought on one
unlocks the others. You can also
[build it from source](https://github.com/leogaudin/opencaptions/blob/main/apps/ios/README.md) with Xcode.
:::

## On the Mac

It is on the [Mac App Store](https://apps.apple.com/app/id6820548922) too. It is the same app, on
a Mac with Apple silicon (**macOS 15** or later), in one window with the editor laid out wide: the video and the style controls side by side, the timeline under them. It does everything
the phone does, with the Mac's ways of doing it:

- **Import** a video by dragging it from Finder onto the window, with **File → Import Video…** (⌘O), or from Photos.
- **Click** the video to play or pause (the Space bar does too), **double-click** a word to fix it, **drag** the
  caption to move it (it snaps to the centre lines and the margins), and **pinch** on the trackpad to change its size.
- **Save…** asks where to put the captioned video, named after the project (⌘E opens the save options). Share and
  Photos are there too.
- **Settings** is a window of its own (⌘,).

One purchase of Pro covers the iPhone, the iPad and the Mac, with no account: it is the same App Store app.

## Bring a video in

Tap **+** on the Projects screen to pick one from Photos. A video can also come from outside the app:

- **Open in**: in Files, or in another app that shares a video file, choose OpenCaptions.
- **Shortcuts**: the **Caption a Video** action opens any video on the import screen. A shortcut with that action,
  set to show in the share sheet, puts OpenCaptions in the Photos app's share sheet too.

## Make captions

1. **Add a video** from your photos. You see it with its length and size, and can rename it, before it is imported.
2. **Transcribe.** The sheet asks, as the web app does, for the spoken language and then a speech model among
   those that cover it, the one recommended for that language already chosen. The first use of a model
   downloads it, and a card shows the progress. From version 1.11, on iOS 26 or later, your first captions need no
   choice of model: until you download one, Apple's built-in model is used where it covers the language, and **Choose
   another model** shows the rest. Already have subtitles? **Use a subtitles file** on the model
   step takes an SRT or WebVTT file instead, and nothing is transcribed.
3. **Edit.** The video takes the screen with a compact timeline under it. Tap to play or pause. The corner button takes the picture full screen, leaving a smaller timeline under it.
   While paused, **drag** the caption to move it (it snaps to the centre lines and the margins, with a small haptic tick),
   **pinch** to change the size, and **double-tap** a word to fix it. Drag the edges of a caption on the
   timeline to retime it, pinch the timeline to zoom, and scrub by dragging it.
4. **Style.** Open the style controls: the same forty-one looks and the same settings as the web.
5. **Save.** Choose the size and frame rate. Videos are saved as H.264, or 10-bit HEVC when the video is HDR,
   and HDR videos stay HDR.

Your work is saved by itself, after a quiet moment and whenever you leave the app. There is no Save button.
Undo and redo are in the toolbar.

## Speech models on the phone

| Model | Download | Notes |
|---|---|---|
| **Whisper Small** | 217 MB | OpenAI's smaller, less precise model. |
| **Parakeet Redux** | 220 MB | NVIDIA's smaller, less precise model, for 25 European languages. It does worse in noise. The first time it is optimized for your device, which takes several minutes (see below). |
| **Cohere Transcribe 2 Nano** | 585 MB | Cohere's small, precise model, for 14 languages: Arabic, Chinese, Dutch, English, French, German, Greek, Italian, Japanese, Korean, Polish, Portuguese, Spanish and Vietnamese. In them it is as accurate as Whisper Large v3 or better, about five times faster, and it detects the language itself. |
| **Whisper Large v3** | 627 MB | OpenAI's bigger model, the best all-round accuracy, for about 100 languages. |
| **Parakeet Ultra** | 632 MB | The default: NVIDIA's bigger model, fast, for 25 European languages. |
| **Apple Speech** | Built into iOS 26 and later | Needs no download from us; Apple fetches each language the first time. A little less accurate than the recommended models. |

Models are downloaded once and run on the phone.

**The first transcription is slower.** A model must be optimized for your device's Neural Engine before it runs
fast, and the screen says "Optimizing for this device…". It takes from about half
a minute (Parakeet Ultra on an M1 Mac) to several minutes (the biggest models on an older iPhone). The system keeps
the result, so every later load takes a few seconds. It is done again after an update of OpenCaptions or of
iOS or macOS, because the result belongs to that exact version of the app and of the system.

 Only the models that cover the language you chose are
shown, and one is marked **Recommended**: Parakeet Ultra for its 25 European languages, Cohere Transcribe 2 Nano
for Japanese, Korean, Chinese, Arabic and Vietnamese, Whisper Large v3 for the others. The model you pick for a
language is the one offered for it next time. **Settings** lists the models with their size on disk, and you can
delete the ones you do not use.

A transcription and a save both need the app open, so keep it on the screen until they finish; the screen
stays on meanwhile. If the speech model skips a loud stretch, a **second pass** re-reads it and keeps only the words two readings agree on.

## Use your own server instead

If you [run an OpenCaptions server](../self-hosting/installation.md) with a graphics card, the phone can send
the audio there for a faster transcription. The video itself never leaves the phone, only its audio, and
only if you set this up.

1. In the web app, open **Account** and create an API key in the **API keys** section. It comes with a
   QR code and a link.
2. On the phone, scan the QR code with the Camera and tap the banner that appears. Or open **Settings**,
   find **Where to transcribe**, and paste the link, or enter the address and the key.
3. Choose **Remote server** there. The app asks before it accepts a server from a link.

The app says whenever audio is about to be sent to a server, and names its host.

## Free and Pro

The free app has everything you need to caption a video and save it up to 1080p at 30 fps, with a small
mark in the corner. **Pro** is a single purchase, with no subscription: it removes the mark and adds 4K,
60 fps, HDR, and every caption style. The code is the same either way,
and a [build you make yourself](https://github.com/leogaudin/opencaptions/blob/main/apps/ios/README.md) has
everything unlocked.

Every caption style can be tried on your own video, Pro ones included: only saving the video with one needs Pro. To see
what Pro adds, tap the mark in the preview, or choose **No watermark** when you save.

## Accessibility

Text follows the size you set in iOS, up to more than twice the default, and the screens scroll when it needs the
room. The timeline's labels stay one size, to fit its tracks. Controls are named for VoiceOver, and the secondary text
keeps a contrast of at least 4.5:1 on every surface, in both themes.

## Privacy

The app has no analytics and no tracking. Your videos stay on the device. The only network requests are
model downloads, Google Fonts for a font that is not bundled, and the server you connect yourself. See the
[privacy policy](https://github.com/leogaudin/opencaptions/blob/main/PRIVACY.md).
