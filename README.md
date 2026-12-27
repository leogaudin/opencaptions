<div align="center">

<img src="apps/ios/OpenCaptions/Resources/Assets.xcassets/AppIcon.appiconset/icon.png" alt="OpenCaptions" width="112" height="112">

# OpenCaptions

### Animated captions for your videos. Open source, private, and on every device you have.

Word-by-word animated captions, from speech models that run on your own machine.<br>
No subscription, no upload, no watermark you can't remove.

<br>

<a href="https://apps.apple.com/app/id6820548922"><img src="https://img.shields.io/badge/Download_on_the-App_Store-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download on the App Store" height="40"></a>

<br><br>

**[Try it in your browser](https://opencaptions.app)** &nbsp;·&nbsp;
**[Self-host it](#self-host-it-in-one-command)** &nbsp;·&nbsp;
**[Use it from Claude](#use-it-from-claude-and-other-agents)** &nbsp;·&nbsp;
**[Documentation](https://docs.opencaptions.app)**

<br>

[![License: AGPL v3](https://img.shields.io/badge/license-AGPL_v3-blue.svg)](LICENSE)
[![CI](https://github.com/leogaudin/opencaptions/actions/workflows/ci.yml/badge.svg)](https://github.com/leogaudin/opencaptions/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/leogaudin/opencaptions)](https://github.com/leogaudin/opencaptions/releases)
[![npm](https://img.shields.io/npm/v/opencaptions?label=npx%20opencaptions)](https://www.npmjs.com/package/opencaptions)
[![Stars](https://img.shields.io/github/stars/leogaudin/opencaptions?style=flat)](https://github.com/leogaudin/opencaptions/stargazers)

<br>

<img src=".github/readme/looks.gif" alt="The same line of dialogue captioned in six looks: Glint, Rays, Marker, Knockout, Elastic and Signal" width="900">

<sub>Six of the looks, each word timed to the voice. Clip: <a href="https://studio.blender.org/projects/sprite-fright/">Sprite Fright</a> by Blender Studio, CC BY 4.0</sub>

</div>

<br>

## Why OpenCaptions

### 🔒 Private by default

The speech models run on your phone, your Mac or your own server. Your video never goes to anyone else's cloud, and there is no telemetry, no tracking and no account to make.

### 🎯 The preview is the export

One Rust engine draws the captions in the editor and in the final video, byte for byte the same on every platform. What you see is [exactly what you get](https://opencaptions.app/blog/the-preview-is-the-export/).

### 🧩 Everywhere you work

An iPhone, iPad and Mac app, a web editor you host yourself, and an MCP server so Claude, Cursor or a script can caption a video for you.

## Get it

| | Where it runs | How |
|---|---|---|
| 📱 **iPhone, iPad and Mac** | On the device, no server and no account | [App Store](https://apps.apple.com/app/id6820548922): free, Pro is one purchase |
| 🌐 **In your browser** | The looks on a sample clip, nothing to install | [opencaptions.app](https://opencaptions.app) |
| 🐳 **Self-hosted** | Your computer or server, the full web editor | [`docker compose up -d`](#self-host-it-in-one-command) |
| 🤖 **From an agent or a script** | Your computer, with Node.js and FFmpeg | [`npx opencaptions`](#use-it-from-claude-and-other-agents) |

## What it does

<img src="docs/screenshot.webp" alt="OpenCaptions editor: a video with word-by-word animated captions next to the style panel, over the caption timeline" width="100%">

- **Transcribes word by word** with Parakeet, Whisper, Cohere Transcribe or Omnilingual ASR (about 1,600 languages), on your machine, through the OpenAI API with your own key, or on another OpenCaptions server, like a GPU box at home. You pick the language first and get only the models that understand it, with one recommended.
- **Dozens of animated looks** and a full style panel: fonts, colours, outline, background, animation, position, and blend modes as in Photoshop. Make one word stand out, and see where Reels, TikTok and Shorts put their buttons.
- **A real editor**: retime captions on a timeline, fix a misheard word right on the video, or replace a word everywhere at once.
- **Exports** a burned-in MP4, WebM or ProRes video; SRT, VTT and JSON subtitles; or the captions alone, on a green screen or with a transparent background, for your video editor.
- **Imports** the SRT and WebVTT files you already have, and styles them like any transcript.
- **Every script**: Latin, Cyrillic, Arabic, Hebrew, Indic, Thai and CJK, in an interface translated into 19 languages.

## Self-host it in one command

You need Docker Compose v2.24 or newer and one file:

```bash
curl -LO https://github.com/leogaudin/opencaptions/releases/latest/download/docker-compose.yml
docker compose up -d
```

Open <http://localhost:5173>, create an account, and drop a video in.

<details>
<summary>Versions, building from source, and a word on security</summary>

<br>

The compose file runs the latest release. To stay on one, pin it with
`OPENCAPTIONS_VERSION=1.10.0 docker compose up -d`. `OPENCAPTIONS_VERSION=edge` runs the main branch
before it is released, without support ([versions](https://docs.opencaptions.app/self-hosting/backups-and-upgrades/#versions)).

To build from source, clone the repository and run `docker compose up -d --build` (or `make up`).
A GPU makes transcription much faster: see [GPU acceleration](https://docs.opencaptions.app/self-hosting/gpu/).

> [!IMPORTANT]
> The web UI listens on every interface and signup is open. On a shared network or a public
> host, read [Security](docs/self-hosting/security.md) first.

</details>

## Use it from Claude and other agents

No server needed. With Node.js and FFmpeg installed, the speech model and the engine run on your computer.
In Claude Code, one line installs the tools:

```text
/plugin install opencaptions --marketplace leogaudin/opencaptions
```

Any other MCP client runs `npx -y opencaptions mcp`, and a script runs:

```bash
npx opencaptions caption reel.mp4 --look Bold
```

With an API key from your own server, the same tools run there instead, with every language and the web
editor. Setup for each client is in [From Claude and other agents](https://docs.opencaptions.app/guides/agents/).

[![leogaudin/opencaptions MCP server](https://glama.ai/mcp/servers/leogaudin/opencaptions/badges/score.svg)](https://glama.ai/mcp/servers/leogaudin/opencaptions)

## How it works

```mermaid
flowchart LR
    V[Your video] --> S[Speech model<br/>Parakeet · Whisper · Cohere · Omnilingual]
    S --> T[Transcript<br/>every word timed]
    T --> E{{Rust caption engine}}
    L[Look and style] --> E
    E -->|WebAssembly| P[Live preview<br/>web editor]
    E -->|C interface| A[iPhone, iPad<br/>and Mac app]
    E -->|native| R[Render server<br/>MP4 · WebM · ProRes]
```

The engine is deterministic: no platform maths, integer blur, the same bytes from every build. Its
tests draw the same scenes natively, in WebAssembly and in the Swift package, and compare them.
The [architecture](docs/project/architecture.md) and [engine](docs/project/engine.md) pages go further.

## Why is there a Pro?

The app is free. Pro is one purchase with no subscription: it removes the mark on saved videos and adds
4K, 60 fps, HDR and every caption look. All of that code is here, and
[a build you make yourself](apps/ios/README.md) has everything unlocked. The App Store version costs
money so that someone signs it, ships it and keeps it working.

Comparing with Submagic, Captions, Zeemo or CapCut? [Here is an honest comparison](https://opencaptions.app/alternatives/),
including where they are ahead.

## Status

The iPhone, iPad and Mac app is on the App Store, and the self-hosted stack has tagged releases. What changed
in each one is in the [changelog](CHANGELOG.md). New looks and fixes reach
[the TestFlight beta](https://testflight.apple.com/join/KZg5PYky) first: join it to try them early and tell us
what you think.

## Learn more

| | |
|---|---|
| 📖 [Documentation](https://docs.opencaptions.app) | Guides, self-hosting, the HTTP API and the reference, from plain Markdown in [docs/](docs/index.md) |
| 🖥️ [Self-hosting](docs/self-hosting/installation.md) | Installation, configuration, security, GPU acceleration, backups |
| 🏗️ [Architecture](docs/project/architecture.md) | How it works, including the engine and the iOS app |
| 📱 [iOS app](apps/ios/README.md) | Building and running it yourself |
| ✍️ [Blog](https://opencaptions.app/blog/) | Benchmarks of the speech models, and how the engine works |
| 🛡️ [Security policy](SECURITY.md) | The threat model, and how to report a vulnerability |

## Contributing

Bug reports, looks, translations and code are all welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers the
development setup and the one acceptance gate, `make ci`, which runs every check GitHub CI runs.

## License

[AGPL-3.0-only](LICENSE). If you offer a hosted version of OpenCaptions, the AGPL requires you to
publish your modifications. Contributors accept a [CLA](CLA.md) so the maintainer can also ship
the code where the AGPL cannot go, such as the App Store. Third-party components keep their own
licences, see [NOTICE](NOTICE). The name and the icon are covered by the
[trademark policy](TRADEMARK.md).

Built and maintained by [Leo Gaudin](https://github.com/leogaudin).

## Support the project

OpenCaptions is free and has no tracking. If it is useful to you, a ⭐ helps others find it, and you can
support it with crypto:

<table>
  <tr>
    <td align="center"><b>BTC</b><br><img src="docs/donate/btc.png" alt="BTC address QR code" width="140"></td>
    <td align="center"><b>ETH</b><br><img src="docs/donate/eth.png" alt="ETH address QR code" width="140"></td>
    <td align="center"><b>XMR</b><br><img src="docs/donate/xmr.png" alt="XMR address QR code" width="140"></td>
  </tr>
</table>

```text
BTC  bc1qac8u7xc5zan6a6fng8gqp7drapau9208d0l9wp
ETH  0xc5C9fE87f10BdC4FecEF9De48cD3ba942640774e
XMR  86bcvPxVaqpTgXuk7FPuJa9sYXbUZnAAFj1sdSiSpr8bWpmW2VhMAF4dzXP2Lead3XFRDurqHnYcKNC2RLPQWvVJ9hbM2Kg
```

[![As seen on Open Source Alternatives](https://www.opensourcealternatives.to/badge-osa.svg)](https://www.opensourcealternatives.to)
