# Changelog

Every change to OpenCaptions, from its commit messages.
## 1.11.0 (2026-12-31)

On the App Store for iPhone and iPad; the Mac version follows once Apple has reviewed it.

### Features
- In the app: every caption style can be tried on a video, and only saving with a Pro one asks for Pro
- In the app: the first captions need no download on iOS 26 and macOS 26, with Apple's speech model until another is chosen
- In the app: tap the mark on the video to see what Pro adds
- The website's demo tries the looks on your own video, transcribed in the browser
- A page each comparing OpenCaptions with Submagic and CapCut

### Fixes
- In the app: the preview's captions change at once when a style is picked
## 1.10.0 (2026-12-26)

The version of the iPhone, iPad and Mac app now on the App Store; from here on, the app and the rest share one number.

### Features
- In the app: translate captions, emphasize key words, share a preset as a link, and caption several videos in one go on the Mac (with Pro)
- The home page offers the app first on Apple devices, and the server elsewhere

### Fixes
- App Store Connect no longer refuses a token made by a clock that runs a second fast (maintainers' script)
## 1.9.3 (2026-12-25)

### Fixes
- Saving as MP4 no longer hangs with FFmpeg 9 on some voices (the npm package)
## 1.9.2 (2026-12-23)

### Features
- Emphasize key words, the word that carries each sentence marked in one step (in the app, from 1.10)
- Caption several videos in one go on the Mac, one look and one language, into the folder chosen (with Pro, from 1.10)
- The safe zone checker in Spanish, Portuguese, French, German, Italian, Indonesian, Turkish and Japanese

### Fixes
- Japanese, Chinese and Thai are cut into phrases, instead of one word a sentence wide or one word a character
- The server's av library moves to 18.1.1: 18.1.0 was withdrawn for corrupting memory on some audio
## 1.9.1 (2026-12-22)

### Features
- Share a preset as a link, which shows it moving on the site and adds it to your own in the app (from 1.10)
- A safe zone checker, to see what Reels, TikTok and Shorts cover on any vertical video
- Translate captions, on the device, into a copy of the project (in the app, from 1.10)

### Fixes
- Save as a preset reads on a light background, and goes under its title where the language is long
- Chinese, Japanese and Korean captions are drawn with their fonts, and a save no longer hangs with FFmpeg 9
- No space between words in Chinese, Japanese, Thai, Lao, Burmese and Khmer, as those scripts are written

### Tests
- Every built-in preset survives being shared, held where both the engine and the presets are
## 1.9.0 (2026-12-22)

### Documentation
- What's new for 1.9.0, and remake slide 2 alone, on the model step

### Features
- Save your own presets, kept with your account on the web and on the device in the apps
- Save a video's style as a preset, and use it on later videos

### Fixes
- The Mac capture script runs with no language set
## 1.8.0 (2026-12-18)

### Documentation
- Draft a post on the app's speech models measured through its own code, and the language-first choice
- A README that shows the looks moving before it explains them
- Say where Cohere's Nano runs (the app, not the server yet) and what the grey bars are
- The README shows the best looks, an App Store badge that loads, and no look count to drift
- The README's reasons are headings, not table cells
- Publish the post on measuring the app's speech models and the language-first choice
- The Reels page shows where the apps' buttons go, and llms.txt names Cohere Nano, 19 languages and the use-case pages
- The README shows the MCP server's Glama badge
- Publish the post on making the reels from code and captioning them with npx opencaptions
- What's new for 1.8.0 in every language: Emphasize, Ripple, and the apps' buttons on vertical videos

### Features
- App Store slides in Arabic, Hindi, Vietnamese, Thai and Traditional Chinese, Arabic headlines laid from the right
- Ripple, a look in which each word sends a wave through the letters, which bob, lean and settle
- Emphasis, a word marked to stand out is set larger than its line in every look, on the web, the iPhone and Mac app and for agents
- Show where Reels, TikTok and Shorts put their buttons over a vertical video, from data the app shares
- Show where Reels, TikTok and Shorts put their buttons over a vertical video, as the web does
- A new vertical video starts with its captions above the buttons Reels, TikTok and Shorts lay over the bottom, and a look applied by an agent keeps them where they are
- The Mac listing can have its own keywords, set for its six biggest markets
- The Mac's first slide shows a wide video podcast, so its caption reads in search results
- The Mac's wide first slide sets its caption at 150, so it reads in search results

### Fixes
- The raw transcript editor keeps the words marked to stand out instead of clearing them on apply
- A look aligned to another edge moves the caption by the editors' rule, not to the look's own place
- --help after a command prints the help, and a mistyped option is a usage error, not a stack trace
- The Mac's top bars share their line with the window's buttons, with no empty strip above them
- The wordmark is plain heavy text, not a black block
- The Mac's bigger first caption applies in every language, not only the first

### Maintenance
- The weekly page watches the Cohere Transcribe 2 Nano model the app downloads

### Tests
- The watermark test looks for the mark where a tall frame has it since it moved below the apps' header

## 1.7.0 (2026-12-09)

### Features
- Cohere Transcribe 2 Nano in the iPhone and Mac app, measured against the app's other models
- The spoken language first, then the models that cover it, one recommended, chosen by the engine everywhere

### Fixes
- The App Store archive can remake Xcode's development profile with the API key, as after a new capability
- The Recommended badge reads in the yellow button's colours, solid yellow with dark text

### Maintenance
- Release 1.7.0
## 1.6.1 (2026-12-07)

### Documentation
- The README, the engine page and the docs sidebar link to the blog
- Omnilingual ASR and Qwen3-ASR measured as candidates: accuracy, speed and word times
- Qwen3's aligner still puts the first word after a pause seconds early
- The speech model post in shorter, plainer sentences
- Plainer lines in the speech model post
- Publish the speech model post
- What's new in 1.6.1 on the App Store, in every language

### Features
- A blog at opencaptions.app/blog, and its first post, The preview is the export
- Each blog post gets its own link card and a Markdown copy, and every docs page is served as Markdown for agents
- Blog drafts stay off the site unless the build asks for them, and posts can have bar charts and tables
- A post ends with the blog's other posts
- Blog charts in the site's yellow, a dot chart for error rates, and a chart's numbers kept in the post's Markdown copy
- Make OpenCaptions easier for search engines and AI assistants to find and recommend
- Omnilingual ASR, for the languages Whisper transcribes poorly, on the server and in the npm package
- Agents choose a speech model for a language from what was measured of each
- Each documentation page has its own link card
- Float, a style setting that lets each caption wander slowly about where it is placed, with any look
- Float grows each caption in, rests, then lets it drift up and away leaning a little, each its own way
- Float wanders like After Effects' wiggle, one smooth noise that carries on across captions, and each caption grows in

### Fixes
- Asc.py cancel-review also takes back a version that is being reviewed
- The compose file runs the latest release, edge only when asked for, and the security policy says what is supported
- The GPU image no longer takes the API image's latest tag
- The Markdown copies and the llms files say they are UTF-8
- Model and format notes are translated, and say what was measured; the docs stop calling Whisper Small the quick option
- The site, its FAQ and the docs say captions can also be saved on a transparent background
- The Claude Desktop extension lists the speech_models tool
- The extension check expects the speech_models tool too
- The iPhone app holds one speech model at a time, asks for more memory, and says which model was at work when iOS closed it

### Maintenance
- Stop pinging IndexNow for the docs host, which Bing refuses
- Release 1.6.1

### Tests
- The model picker's list is the iPhone app's, then Omnilingual
## 1.6.0 (2026-12-03)

### Changes
- The in-flight and finished job states are named once, beside the Job model, and an unused header constant is gone
- Parakeet's pieces become words and segments in the engine, for the agent and the iPhone alike
- One field component for the sign-in forms, shared classes for fields, errors and submit buttons, and dead code gone (Disclosure, clipVideoUrl, the agent's styleFor)
- Two compiler warnings in the project list gone: the photo picker's label is Sendable, and an unused binding is a test
- The server's captioner is its own module (server.ts), beside local/, and captions.ts holds only what both share
- The bar a new password is held to is written once, for registration, reset and change
- A model option is no longer called a Whisper one on the web (Parakeet is offered too), and an unused theme radius is gone
- Both transcription tasks fetch, extract and transcribe through one function, and finish the same way
- The engine reads text handed to it through one helper, and the web's autosave reads the editor's snapshot
- The transcript is its own crate, apart from the drawing
- No background saving on iPhone: a save needs the app on the screen

### Documentation
- The public TestFlight beta, in the README and on the support page
- The agents guide links to the server's listing on Glama

### Features
- The app and its App Store listing in Ukrainian
- Rate the app and send feedback from Settings, and a finished video counts toward the rating prompt however its sheet is closed
- Captions end at sentence ends, share their words evenly, and end on a comma when one is near
- Captions from a subtitle file you already have, on every app
- The app and the web in Arabic, Hindi, Vietnamese, Thai and Traditional Chinese, and the web in Ukrainian
- Inverted, a look whose letters invert the video under them
- Blend modes as Photoshop has them, laid alike by every app, and two looks made with them
- Replace words, to put a word or phrase right everywhere it is said in one go
- Exports with a transparent background: the captions alone, their soft edges kept
- Morph, a look in which each line melts into the next

### Fixes
- Imported words carry their confidence as every transcript's do, and the tests read the shared fixture's new words
- The account page's buttons and messages are translated, as every other screen's are
- The OK of the app's alerts is translated, as the system's own is
- The warnings left in the builds and the tests are gone: the Mac's menu actions compare equal, Vite's config uses import.meta.dirname, and the server's tests close the databases they open
- The web image builds the engine's WebAssembly with the transcript crate beside it
- A video of an odd size is saved at its own size by the server and the agent, as the app saves it
- The Blend tab's note is the text its translations are kept under
- The Blend tab's tiles show each mode on sample colours, over a ground from light to dark
- Clearer translations of Undo, of a transparent background and of found words
- Glows and soft shadows fade smoothly instead of in rings, and Rays' beams fade out before their box ends
- Glows, soft shadows and smooth edges at their real brightness, and over HDR only the letters brightened
- Rays' dark rim wraps every corner of the letters instead of leaving a notch

### Maintenance
- The App Store slides' words in Ukrainian
- What's new in 1.6.0, in all nineteen languages
- Release 1.6.0

### Tests
- The timeline test waits for the playhead to follow the seek, which it does on the next frame
- Parakeet's languages are held to the shared list, as the server's and the app's are
- The server's and the agent's audio windows are held to the same shared cases
- The export that keeps reporting reports well within the stall limit, so a busy runner does not stall it

### Style
- Format the renamed model helper
## 1.5.0 (2026-11-30)

### Changes
- Fewer, better looks: eleven presets and word looks are gone, Rays is free and Paper is Pro

### Documentation
- What's new in 1.5.0

### Features
- Glint, Liquid, Depth, Trailer, Fill, Weight, Rays and Echo lead the presets and the demo opens on Glint; the App Store slides are captured in those looks
- An alternatives page on the root domain, linked from the footer and the sitemap
- Campaign addresses for the App Store listing, so analytics can say where installs come from
- Embers, Shatter, Spray, Resolve and Spotlight

### Fixes
- Glint loses its star, Trailer opens the space between its tracked words, Block's rectangle clears sooner, Saber's glow settles earlier, and the Terminal look is removed
- Trailer loses its dark vignette, and the Liquid preset is removed (the animation stays)
- Format presets.json after the Liquid preset's removal
- Trailer fits its widest row inside the frame while the wide tracking draws in
- Trailer keeps every letter inside the box its line paints in, so the wide tracking never cuts a word's first letters
- The free-export mark sits below the header of the short-video apps in a tall frame
- A 4K export is no longer ended by the system for memory

### Maintenance
- The App Store slides stop where each look has drawn itself: the first on a line that has come in, the last once Depth has focused its word
- The iPad slides leave the style sheet closed: the presets are beside the video there, and the sheet covered the caption
- A script turns a clip into a promo reel: 9:16, captioned in one of the striking looks, with an outro for the app
- Remove the promo script from the repository, it is personal tooling
- Release 1.5.0

### Tests
- The sitemap test expects the alternatives page beside one page per language
- The mark is looked for below the header, where the engine now draws it in a tall frame

### Revert
- Spotlight is gone
## 1.4.0 (2026-11-27)

### Documentation
- Four use-case pages for what people search for: captions on an iPhone, alternatives to the hosted tools (from their pricing pages), burning subtitles in or exporting SRT and VTT, and captions for Reels, TikTok and Shorts

### Features
- The Claude Code plugin meets the Claude directory's checklist: a pinned launcher, a README that says what it runs and fetches, an icon; release.sh bumps the pin and the version check holds it
- Twenty-six cinematic looks, built like motion-design titles, and Pulse follows the voice's loudness
- The most striking looks lead the presets and the demo, which opens on Rays and carries its clip's loudness for Pulse; the Stretch look is Elastic everywhere, as its animation is named

### Fixes
- The demo's video plays on an iPhone again: a Worker answers the clips' Range requests, which Safari needs and Cloudflare's static assets answer with the whole file

### Maintenance
- The release steps push the tag first and main once npm has the version, since the plugin on main pins it
- Release 1.4.0
## 1.3.4 (2026-11-24)

### Documentation
- The pinning examples name the latest release (1.3.3, not a 0.1.0 that never existed); release.sh bumps them and the version check fails on a stale one
- Claude Desktop installs the extension from the release's .mcpb file

### Features
- FFmpeg is found in the Homebrew folders and in OPENCAPTIONS_FFMPEG, so a desktop app that starts the server with a short PATH still finds it
- A Claude Desktop extension: the manifest, a build script, and a CI check that the bundle starts
- The tools that change nothing declare themselves read-only, so a client such as Claude Desktop does not ask before listing looks or reading a transcript

### Maintenance
- Each release tag creates a draft GitHub Release with the Claude Desktop extension attached
- Release 1.3.4
## 1.3.3 (2026-11-21)

### Maintenance
- The npm package is published with Trusted Publishing, signed in as this workflow with no token
- Release 1.3.3
## 1.3.2 (2026-11-12)

### Fixes
- Known vulnerabilities fixed in the lockfiles: rustls, rustls-webpki and webpki-roots in the engine, filelock and certifi in the API, undici, fast-uri and postcss-selector-parser in the docs, source-map-js in the web
- A change is committed before its response is sent: the session dependency is function-scoped, so a client never reads the row from before its own write

### Maintenance
- Glama.json names the maintainer, so the Glama listing can be claimed
- Release 1.3.2

### Tests
- The word looks test deals over 64 words, so it cannot fail by chance (4 words dealt none 1 run in 16)
## 1.3.1 (2026-11-11)

### Documentation
- The docs home, both llms.txt, the press kit and the landing page name the agent package and that it runs with no server; the Mac is in the site's llms.txt

### Fixes
- The npm and MCP Registry descriptions say the package runs on the computer, not only on a server

### Maintenance
- Release 1.3.1
## 1.3.0 (2026-11-10)

### Changes
- The FFmpeg command and the export formats are shared data the npm package can use: encode::plan in the engine library, render_formats.json in the API

### Features
- The opencaptions package captions on the computer with no server: Parakeet Ultra through sherpa-onnx, the engine's WebAssembly and encode::plan run by FFmpeg, a project file beside the video

### Maintenance
- Release 1.3.0
## 1.2.1 (2026-11-10)

### Fixes
- Words heard apart are joined into one that spans them, from the agent's fix_words, and the MCP Registry listing waits for npm and survives a rerun

### Maintenance
- Release 1.2.1
## 1.2.0 (2026-11-10)

### Documentation
- The Mac app is on the App Store, on the site, the docs and the press kit
- Captioning from Claude and other agents, the Claude Code plugin, and the README's install line

### Features
- The opencaptions package captions a video from Claude, Cursor or any MCP client, and from the command line

### Maintenance
- Release 1.2.0
## 1.1.0 (2026-11-05)

### Documentation
- The images are published for arm64 now
- Use-case pages for the questions people actually ask: bold word-by-word captions, self-hosting instead of a subscription, Whisper with Docker, and green screen captions
- The listing's names and keywords work harder: a local name in each language, no word repeated from the name or subtitle, and the freed space used
- A press kit: the facts about OpenCaptions in one place, including what it does not have
- Support has an address and a page of its own: support@opencaptions.app, the short link, the press kit and the privacy policy
- The review notes say what is new in 1.1 and answer the AI and face data questions up front
- The privacy policy speaks of the device, not the phone

### Features
- Ask for a rating when someone leaves their second finished video, once per version, and never after a failed save
- Settings links to the full licences and credits, which name Parakeet and FluidAudio too
- A video can come from outside the app: Open In from Files and other apps, and a Caption a Video action in Shortcuts, both landing on the import screen
- Scripts/asc.py checks the listing against Apple's limits and sends it to a draft version; What's New for 1.1 in 13 languages
- Text follows the system text size, secondary text passes contrast on every surface, and Apple's accessibility audit runs as a UI test
- The Mac listing in 13 languages, kept as what differs from the phone's, with a check that no phone is left in it
- Store screenshots in 13 languages: the words in one file, the app and its captions translated, a face for each script, and an upload to a draft version
- Asc.py attaches a build, sends the review notes and the Mac's slides, and submits a version for review
- Mac slides from the same script, with the debug app kept away from the real home
- A weekly page of the store, crashes, the repository and the speech models
- Asc.py takes a version back from App Review, and the subtitles name no device, for the Mac
- Asc.py releases an approved version

### Fixes
- Open In keeps the file in place, as macOS requires, so the Mac app builds again
- The editor no longer reads the dismiss action: since Open In it re-rendered the screen without end on iOS 26.7, which froze the app when a project opened
- The Mac app has an icon of its own, and its upload finds the installer certificate
- The Mac names macOS where the phone names iOS, and its slides show numbers in the slide's language
- A size reads 1080p in every region, not 1,080p, and English and iPad slides come from the same script
- The Mac's top bar sits closer to the window's edge, and its export panel has room under the last button

### Maintenance
- Edge images are built for arm64 too, so the default compose file runs natively on an Apple-silicon Mac
- Version 1.1.0, for the App Store update: not tagged yet
- Release 1.1.0

### Tests
- The transcribe sheet's way back is driven by real taps
- Every build of the engine is held to the same frames: native, WebAssembly and Apple
- The same frames in Arabic, Hebrew, Devanagari and Thai, where shaping does the most
## 1.0.0 (2026-11-04)

### Changes
- Own the caption timing offset
- Edit captions one word at a time
- Serialized engine state instead of per-thread
- Presets as shared data, default style from them
- One layout tree with a timeline dock
- Drop the transcript list; edits live on the preview and timeline
- A word edit keeps its inner spaces as one word; drop the pipeline version; pinch while dragging
- The preview draws only what changed while a video plays
- A pause is judged against the speaker's tempo, not a fixed number of seconds
- Drop the stray-mark joining, rename Edit text to Edit JSON, colour the JSON
- The web app is compressed, cached by what changes, and loads the editor on demand
- Captions with fades, shadows and glows draw 2 to 14 times faster, to the same pixel
- Drop key words and emphasis: the rule, the Key word toggle, the size setting and the C ABI call
- Engine maths read as ramp, lerp and named easing
- Split the scene into layout, animation, drawing, pixels and renderer
- One list of animations in the engine tests and the web types
- One segment builder for the transcription providers
- The editor fetches script fonts when a caption needs them
- The iPhone app does not keep Parakeet v3's id or files
- The preview's drawing and caption state is a core shared by the platform hosts
- Whisper's five tuning thresholds are constants, not settings, and the iOS debug launch switches are listed in one place
- The Whisper voice filter and second look, the Postgres port, the render server address and the entitlement policy are constants in the code, not settings
- The server drops Whisper's voice filter and second look, which were never on: the dead code and its tests are gone
- The render server works out its own fallback fonts and reads them from the API with the job's token
- The engine ABI holds one scene per handle, and the web page runs one WebAssembly module
- One catalog of API errors, raised and documented from the same entry
- CI is defined once: each check is a Makefile target in its pinned container, and GitHub runs the same list
- Transcription providers and engines are kept apart: local.py is the local provider, whisper.py an engine, and providers are registered in one place
- No CORS middleware (one origin), and password-reset links need PUBLIC_BASE_URL instead of falling back to a CORS origin
- A job always has an owner: jobs.user_id is required, and the project fallbacks are gone
- One Postgres driver: psycopg 3 for the API, the workers and Alembic, and asyncpg is dropped
- A project stores no status: the list reads it from the transcript and the transcription jobs, so a failed render no longer marks a project as an error
- Each animation's static facts (boxed, reach, lift, lights the word) are one entry in Animation::traits
- The web's API client is typed end to end: openapi-fetch over the generated paths, with CSRF, the 401 handler and the non-JSON guard as middleware
- One transcription choice on the web: a new project and a re-transcription use the same provider, model and language components
- The render server is behind a server feature and split into modules, so the library the apps link carries no HTTP stack

### Documentation
- Editor timeline and on-preview editing
- The app is built
- A leaner README, the rest moved to a self-hosting guide; test that the watermark stays put
- The store name is OpenCaptions: Auto Captions, and the subtitles no longer repeat it
- Update screenshot
- The README screenshot is a 54 KB WebP instead of a 1.2 MB PNG
- The README screenshot shows the sliding box over a public-domain clip
- Say why a transcription worker handles one job and exits
- Language identification result
- Qwen3-ASR 1.7B and 0.6B in bf16, measured; the int8 build misled
- What Whisper still skips, the Qwen int8 export, Omnilingual for the long tail
- The listening verdicts on the film's 18 empty stretches, scored
- A documentation set (quick start, guides, self-hosting, API and format reference, FAQ) with the design and the speech model report under docs/project
- The speech model report reads as a reference (results, settings, reasons), not as the story of the investigation; the compose file's comments are short
- The architecture page is reordered (the engine, the editors, transcription, languages, then the iOS app in sections) with its run-on paragraphs as lists; the docs commands in Contributing are the make targets
- Seventeen looks, and the architecture names the new ones
- Parakeet Ultra and Redux on the phone, the Photon licence, and credit for the Parakeet models in NOTICE
- Parakeet Ultra on the server and as its default, with the measurements against v3 and Whisper Large v3 Turbo
- Donation addresses with QR codes in the README, and the documentation link at the top
- The API's errors are not claimed to be RFC 9457, and the transcription routes are tagged
- The caption engine has its own page, the architecture page stays an overview, and the animations are a table of eighteen
- The privacy policy says outright that there is no face data, names Apple's speech model, and says a remote server may use a speech service of its own
- The app is out: the README and guides link to it, say what is not on the Mac yet, explain Pro, and the screenshot shows the current editor on an animated film

### Features
- Transport controls in the timeline dock
- Full-width timeline with ruler, tracks and zoom
- Magnetism toward the video's centre lines
- Project skeleton
- Models and the caption engine binding
- Projects stored as files
- On-device transcription with WhisperKit
- The editor's logic layer
- The editor: projects, preview, timeline and style
- Save the captioned video
- Keep HDR sources HDR on save
- Magnetism toward the video's centre lines
- Video-first editor, and a transcription that outlives its screen
- A look of its own
- Light and dark, a tighter header, and a card for editing a word
- Settings tab, a confirmation before importing, and a sturdier save
- Twenty presets in the style of short-form editors
- Trim the model list and default to Large v3 Turbo; fix Save to Photos trap, thumbnail crop
- Keep ten presets; recolour Sunset, set Terminal in JetBrains Mono
- Preset tiles drawn by the engine, a font picker with previews and Google Fonts, and refilling missed speech
- HDR captions at twice reference white, an easier drag, and renaming
- Several words in one word edit, pinch to resize, presets keep position and size
- Save options (format, size, quality, HDR or SDR) and a cache key that knows the pipeline
- The iOS app's look
- A transcription API, and a provider that uses another instance's
- Choose another OpenCaptions server to transcribe on, and pair a phone to this one
- Transcribe on another OpenCaptions server
- Centered confirmations, and a project's size on its card
- A simpler server setting, a one-off source in Transcribe, rename from home only
- The caption follows the fingers live, and the gestures are tested on a simulator
- IOS parity on the home page and style panel, a QR for pairing, and visual fixes
- A frame rate choice when saving
- Size, quality and frame rate when downloading
- The presets in a sideways strip, as on iOS
- Purple Punch is the default, and saving has no quality choice
- Any frame rate when saving, also above the source's
- Preset tiles on a plain card, and the tab bar's content fades into the page
- The playhead stays in the middle and the timeline moves, with undo and redo
- Inline pickers, one tab bar fade, a Download dialog on the web, and a drag then pinch that stays put
- The style panel in tabs on iOS and the web, with tiles for background and animation
- Tiles in a grid that fills the width, no em dashes, and a drag that ignores a second finger
- Faster model load, words per line stay with the video, room under the tab bar, steadier drag
- A free tier with a watermark and limits, and the interface in French, Spanish and German
- Captions in Arabic, Hebrew, Devanagari and Thai
- Asian fonts on demand, twelve interface languages, a price on the Pro sheet, and fixes
- Short labels for automatic language, Subtle among the free styles, a steadier watermark, larger caption sizes, and fixes
- Pinch anywhere around the video, and a drag that follows the finger
- Medium is back, saved videos are called cached videos, the export buttons share a height, and the language guess goes in the diagnostics
- Any save size or frame rate can be chosen, Medium is removed, and the App Store build, privacy manifest, privacy policy and store text are in place
- Karaoke, typewriter and underline animations, a hard extruded shadow, glow, upper case and italic, with six new presets: Karaoke, Bold, Neon, Typewriter, Handwritten and Elegant
- Bold is Montserrat in capitals with a thick black outline carried out into a black shadow, as in the promo video
- Bold draws in Montserrat Black, bundled with the engine like Poppins
- The engine refuses a render that does not carry the token it shares with the render worker
- Eight new caption looks and a green screen export
- Sizes and frame rates are listed as numbers, smallest first, and the launch screen carries the logo
- A Pro row in Settings, the App Review notes, and the store screenshots as a script
- Sunset is removed and Subtitle becomes Plain
- A style has a list of highlight colours, the first being the primary
- Undo and redo, an editable transcript text with subtitle import, flat timeline clips
- The render server refuses what it cannot draw, sends FFmpeg only the captions' box, and cleans up after itself
- Theme choice (system, light, dark) moves to the account settings
- Public demo site for opencaptions.app (Cloudflare Pages)
- Demo polish (system theme, Inter, sound button, autoplay on clip change, icons); reject non-JSON API answers
- Demo clip tooling (make-demo-clip.sh) and per-clip credits in the footer
- A model registry and a second local engine, Parakeet v3 on sherpa-onnx
- Parakeet v3 and Apple SpeechTranscriber beside Whisper (uncompiled)
- An opt-in second look at long empty stretches of a Whisper transcript
- The gap fill reads each stretch twice and keeps what both readings agree on
- Whisper Small and Large v3 Turbo only, default kept loaded; Pro sheet spinner, auto-dismiss and plain buttons; monospaced times
- Transcribe in two steps (where and model, then a flagged language list that follows the model); SpeechModel naming; download card first
- A model's source is shown as an icon (Hugging Face, built into iOS)
- The demo is one looping clip, Sprite Fright (14 s, 720x1280, 1.4 MB)
- The public demo is readable without script: prerendered page, structured data, icons, link preview, crawler files
- The demo page in every language (/fr/, /es/, ...), and copy that names the speech models
- The demo page's outside links open in a new tab
- Boom grows less and is drawn over its neighbours, Lyric no longer zooms, Handwritten gets a marker stroke; Documentary, Gradient and Elegant are gone; Bold second, Paper fifth
- No auto language (the language is always chosen, from the model's list, starting with the device's), no source logos on the models
- The web upload is two steps like the iPhone's (video, provider and model, then a searchable flagged language list that follows the model); no auto language; the API says which languages a model takes
- The gap-filling step reads 'Second pass (n of m)'; the progress bars and spinners are drawn in black and an outlined yellow so they show on a light background
- The demo video pauses while its tab is hidden or it is scrolled out of view
- A Docusaurus site builds the documentation (apps/docs, the pages are docs/), checked by CI and by make ci
- The documentation site is Starlight instead of Docusaurus (485 packages instead of 1316, near-zero JavaScript per page), with the pages still plain Markdown that GitHub shows
- The web and the server offer the iPhone's models (Small, Parakeet, Large v3 Turbo, Large v3), and Re-transcribe asks for the model first, the language below it
- The demo, the README and llms.txt link the documentation site, docs.opencaptions.app
- Motion blur averages eight sub-frames within a shutter of 1/30 s, so moving words smear alike in the preview and the export (default 0.5, Bold 0.6, Boom 0.8, Stickers 0.6, Lyric off), and the shadow offset reaches 40
- Gradient fills, shaded extrusion and the Press animation, with the Chunky 3D look; Bold and Boom take a shaded extrusion
- The Rise animation lifts each word's letters into place one after another (a connected script's word as one piece), with the Cascade look
- Key words (a rule the user overrides with a Key word toggle) are set larger on a row of their own, and the Slam animation drops each word in and jolts the line, with the Slam look
- The Stack layout sets short rows each scaled to the widest one's width, and every animation follows each word's own size, with the Poster look
- The iPhone editor goes full screen from a corner button; the settings drop the spoken language, which follows the last one used; the progress bar loses its outline
- Full screen shrinks the timeline to a ruler and the captions
- Chunky 3D lifts the word being said off a back that stays put, with an extrusion that fades to a back colour; Slam goes without motion blur
- The Drift animation brings words into focus out of a blur, floats the line and brightens the glow of the word being said, with the Glow Intro look
- The iPhone app offers Parakeet Ultra in place of Parakeet v3, and Parakeet Redux as the small download
- The server runs Parakeet Ultra, and makes it the default model
- Parakeet Ultra first on the phone, motion blur and the second Large v3 removed, Pop preset, steadier Slam, model download progress
- A transcription or a save goes on when the user leaves the iPhone app, with progress on the lock screen
- Alignment, letter spacing and stretch, a square background, and the Title Card preset in a bundled Times-style bold
- The app builds for macOS: one multiplatform target, macOS 15, a sandbox, and the platform differences in one file
- A dragged caption snaps its start, middle and end to the margins and the centre, across and down
- The Mac window, menus, Finder import and save panel, trackpad editing, and the Mac archive and upload targets
- Title Card has a faint white glow
- A caption can mix looks word by word, with a BlurIn entrance and a bundled serif
- Editorial preset, and a word can be given one of a preset's looks from the word card
- Picking a preset with looks deals them to the words at random, and Shuffle looks deals again
- Subtitles are written by the engine: cues are the caption lines, with the offset, and the iOS Save sheet shares SRT and VTT
- The site leads to the App Store: its buttons, structured data, Safari's app banner, and short /app, /privacy and /support addresses

### Fixes
- Apply the caption offset to SRT and VTT exports
- Keep a caption drag alive across scene updates
- Chown the cargo cache volume before the engine targets use it
- Transcribe in the spoken language and show real progress
- Play sound
- Stop the save from freezing on a clip with sound
- Calmer transcription, and a model list that reads as one choice
- Fewer Whisper retries per window, so music no longer stalls for long
- HDR captions near the top of the range, so they are brighter than the picture's own whites
- No Dolby Vision metadata in an HDR export, and Save checks there is room
- A failed image build fails the local gate
- A saved HDR video's captions a little brighter
- Grabbing the caption right after tapping play
- A pinch grows the caption about itself, wherever it is
- The watermark stays put under a drag, a pinch lays the caption out live, iPhone is portrait only
- Wider touch areas on the editor's selectors, a big caption's drag and pinch land where the engine puts it, models load as soon as they are downloaded, and the first load says it is slow
- A phone's transcriptions count in the account's usage, the language choice moves to the Account page, the Transcribe sheet can connect or change the server, and the export buttons share a height
- An unsure language guess asks which language it is instead of forcing the guess on the model
- The upload runs with the system tools so Xcode's rsync works, takes another export plist, and the README says why an accented team name needs its own certificate
- The Pro sheet says when the price is loading or unavailable and offers another try, asks the store again when it opens, and puts Restore purchases and Not now side by side
- The diagnostics say why the store offered no Pro product
- A sweep leaves no pale fringe, the multicolour palette is gone, the timeline panel is flat, and a green screen has no sound
- Bold lights its word in yellow again
- Cancelling a server transcription is always a cancellation, however far its request had got
- The preview draws the captions at the size it is shown, whatever the video's resolution
- English purpose strings for Photos and local network were the raw key names
- Outlines, shadows and glows keep their weight when the letters pass 100
- A caption never joins words said a second or more apart
- Transcription stages are stored, stray marks rejoin their word, segments end at long pauses
- A caption's edge can be dragged past a neighbour it touches
- A failed save no longer replaces the editor, saves never overlap, and uploads show progress
- The API no longer blocks on password hashing, fails live jobs at boot, or cuts long tasks short
- The phone no longer lays the captions out again after every save, and does less while it saves
- The demo dev server serves the demo at /, not the application
- Demo dev server builds the engine assets; dark by default; feature sections
- Decode everything by default, voice filter off
- Clippy 1.99 prefers as_chunks to chunks_exact with a constant size
- The demo's dev server fills in the page's head only (the body showed unstyled until the script loaded its styles)
- The compose file pulls the edge images until the first release (there is no latest tag yet, so the one-file start failed)
- Words a speech model invents past the end of the video are dropped (and a transcript left empty is 'no speech')
- The upload page's Next button no longer submits the form as it turns into Create project
- The colour pickers keep the colour they are given while open, instead of being written back to the style's older one (which lost the choice)
- Make docs starts on a fresh checkout (the update check restarted the dev server and lost the pages)
- A caption block wider than the frame is centred and spills over both sides, not out of the right
- The engine library exports only its oc_ functions, so linking it beside FluidAudio's Rust library no longer finds _rust_eh_personality twice
- The timeline panel is as tall as its content, no Fit button, presets two to a row beside the video, Projects and Speech models translated, the language list scrolls to the download, and the import shows its progress and does not copy the video twice
- Letters rise at their word's own size and finish sooner, Slam drops in and blurs less, and Chunky 3D extrudes and colours only the word being said
- A transcription needs the iPhone app open again, since the speech models stop when it leaves the screen
- Preset tiles draw a left or right aligned look centred in its tile, not from the middle of it
- The Pro description no longer promises a speech model that Pro does not lock
- A glow is drawn under the extrusion and surrounds it, so Pop's soft shadow sits below everything
- A test's JSON literal uses a raw string that can hold its own quotes
- The Editorial preset's small words use a light condensed italic, since a variable face is always drawn heavy
- Only transcription models the local provider lists are accepted from a client
- A render prunes only its own format, which has a folder of its own in storage
- The render hash includes the engine's render revision, and is one sorted JSON object
- Editorial's accent word follows the highlight colour, and the background look and the Glow Intro preset are gone; the subtitle exports sit in a menu, the optimizing text is shorter, the language step's back arrow is a plain flag
- The API's render revision follows the engine's, and the Editorial test knows its four looks

### Maintenance
- Script the Apple xcframework
- Debug launch options for simulator screenshots
- Build and test the app on macOS
- The local gate builds each image once, skips the GPU one unless it changed, and cleans up
- Upgrade what Dependabot proposed
- Icon in the README and as the favicon, no Why section, fewer READMEs, a build crash on CI's compiler worked around
- Make ios-ipa exports the signed file, the upload takes an API key, and the export signs with a certificate whose key is in the keychain
- CI caches what it builds and stops what is superseded, the images build leaner, and compose says things once
- Demo clips are cut at 1080x1920
- Remove Dependabot
- Deploy the demo as a Cloudflare Worker with static assets (Pages is in maintenance)
- After publishing, start the compose file alone, from the published images, and check the app answers
- Publish-docs deploys the documentation site to a Cloudflare Worker on main, like the demo (apps/docs/wrangler.jsonc)
- The local CI checks free disk first, runs the browser tests without the multi-GB Playwright image, and keeps 2 GB of build cache
- Translations, the store listing and a test use the ASCII apostrophe
- Lint suppressions work: BLE and RUF100 are selected, so a broad except is a decision and an unused noqa fails
- Make release VERSION=x.y.z prepares a release without making it: manifests, a git-cliff changelog, and the tag commands
- Scripts/asc.py reads App Store Connect from the command line, with nothing to install and the key kept outside the repository
- Release 1.0.0, the version the App Store shows: a changelog from the commits, the first tagged images, and a release script that names the right git-cliff image

### Tests
- Cover editing a word on the preview
- Serialize every suite that uses the engine's scene
- Do not look for an <option> to be visible
- Let the timeline finish coasting before checking that it rests
- A check fails when an iOS purpose string is missing or is its own key name
- Retiming past a neighbour pushes it along, as the engine now does
- The fast-drag test expects the engine's rolling edit
- Parakeet and Apple's model transcribe real speech (opt-in, with the Whisper one)
- The shared transcription fixture lists each model's languages
- The language search spec looks for German by its name
- Assertions wait up to 15 s, since the preview's video and engine start slowly when workers share a machine
- Token mapping and second look held to shared fixtures in Swift and Python
- E2E waits on state instead of fixed delays
- The animation, flag and Parakeet language lists are written once and tested on every side
- An accent word is drawn in the highlight colour, whatever the highlight is, through the Swift engine path

### Revert
- Leave the encoder's Dolby Vision metadata on, as the source has it

### Style
- Ruff format
