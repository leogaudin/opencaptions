# OpenCaptions for iPhone, iPad and Mac

The native app: everything runs on the device, with no server and no accounts. One target builds for
iPhone, iPad and Mac (macOS 15, Apple silicon), as one App Store record. It
reuses the caption engine (`apps/engine`) for drawing and edits, WhisperKit and Parakeet
(FluidAudio) for transcription, and AVFoundation for decode and encode. See
[`docs/project/architecture.md`](../../docs/project/architecture.md).

## Prerequisites (macOS only)

iOS work is **not** part of `make ci` and never required of a contributor who
doesn't touch it: everything else builds on Linux.

- Full Xcode (not just the Command Line Tools):
  `sudo xcode-select -s /Applications/Xcode.app && xcodebuild -runFirstLaunch`
- Rust 1.85+ with the Apple targets:
  `rustup update stable && rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin`
- `brew install xcodegen`

## Make targets

```bash
make ios-engine    # build the engine into apps/ios/Build/OpenCaptionsEngine.xcframework
make ios-test      # run the OpenCaptionsKit tests on the Mac (no simulator)
make ios-project   # generate OpenCaptions.xcodeproj
make ios-build     # build the app for the Apple-silicon simulator
make mac-build     # build the same target for the Mac
```

`ios-test` and `ios-build` need `ios-engine` first. `OC_WHISPER_E2E=1 make ios-test` also runs one
test that downloads the `small` model and transcribes real speech (network, about a minute;
`OC_WHISPER_MODELS=<dir>` keeps the model between runs). Open `apps/ios/OpenCaptions.xcodeproj`
in Xcode to run on a simulator or device.

**A model's first load after every rebuild is slow.** Core ML builds a model's Neural Engine plan on its first
load and caches it, but the cache belongs to the build of the app and to the OS: a rebuild (or an OS update) pays
it again, about 30 s for Parakeet Ultra on an M1 Mac and minutes on a phone. When you time a load or a
transcription, use the second launch of one build. See "Loading" in `docs/project/architecture.md`. (`OC_RESET=1`
in the debug launch switches also wipes the app's projects each launch: it is for screenshots.)

## Debug launch switches

Environment variables the app reads **in Debug builds only** (each use is under `#if DEBUG`, so a release or App
Store build ignores them). They exist for the UI tests and for `AppStore/screenshots/`, to put the app on a
screen without tapping there; on a simulator pass them as `SIMCTL_CHILD_<NAME>=…`. They are not configuration
and nothing outside this repository's tests should depend on them.

| Switch | Does |
|---|---|
| `OC_RESET` | Deletes every project at launch, so a test starts from nothing. |
| `OC_SEED_VIDEO=<file>` | Makes a project from this video if there is none; `OC_SEED_TRANSCRIPT=<json>` gives it a transcript. |
| `OC_OPEN_FIRST` | Opens the first project; `OC_SEEK=<seconds>` moves the playhead there. |
| `OC_TIER=free\|pro` | Starts with the free or the Pro limits. |
| `OC_TAB=settings` | Opens on Settings. |
| `OC_SHOW_STYLE`, `OC_STYLE_TAB=<tab>`, `OC_SHOW_FONTS` | Opens the style panel, on a tab, or the font picker. |
| `OC_SHOW_TRANSCRIBE`, `OC_MODEL_STEP` | Opens the transcription sheet, or its second step (the models). |
| `OC_SHOW_SAVE`, `OC_SHOW_IMPORT=<video>` | Opens the save options, or the import confirmation for a video. |
| `OC_SHOW_CONNECT` | Opens the "transcribe on a server" sheet. |
| `OC_EDIT_WORD` | Opens the editor on the second word. |
| `OC_WHISPER_MODELS=<dir>` | Tests only: keeps the model the Whisper end-to-end test downloads. |

Transcription runs on the phone by default. Settings → "Where to transcribe" can point it at
another OpenCaptions server instead (paste the link the web app's Account page makes when you
create a key); see "Transcribing on a server" in `docs/project/architecture.md`.

## Layout

```
project.yml              # XcodeGen: the app target, signing, resources (the .xcodeproj is generated)
OpenCaptions/            # the app target: SwiftUI views and wiring only
OpenCaptionsKit/         # a Swift package with everything testable
  Sources/…  Tests/…
Build/                   # gitignored: the engine xcframework, DerivedData
```

The simulator and Mac slices are Apple-silicon only; Intel Macs are not supported. The Mac app is the same
target (`supportedDestinations: [iOS, macOS]`): run it from Xcode with the "My Mac" destination, or
`make mac-build`. `make mac-upload` archives and sends it to TestFlight, like `ios-upload` (same API key), and
needs a Mac distribution certificate, its installer certificate and a Mac App Store profile for
`org.leogaudin.opencaptions` (`Config/ExportOptions-macOS.plist` names them). The Mac app is sandboxed
(`Config/OpenCaptions-macOS.entitlements`), so try the archived build, not only a Debug one, before a release.
The Mac draws an app icon as it is, so its shape is in the files: `swift AppStore/mac-icon.swift` makes them from
`icon.png`, and has to run again when that changes.

## Releasing to the App Store

`make ios-upload` archives the `AppStore` configuration (Release plus the `APPSTORE` flag: it starts
free and sells Pro, see `Entitlements.swift`) and sends it to App Store Connect, where it appears in
TestFlight. The build number is the date and time (`IOS_BUILD=<n>` overrides it); the version is
`MARKETING_VERSION` in `project.yml`. It needs an active Apple Developer membership and the App ID
`org.leogaudin.opencaptions` with the In-App Purchase capability. `make ios-archive` stops before
the upload. The store text is in `AppStore/listing.md`, the privacy policy is `PRIVACY.md` at the
repository root, and `OpenCaptions/PrivacyInfo.xcprivacy` is the manifest the app ships.

Three things about the upload. The export runs with the system tools only on the `PATH` (Homebrew's rsync does
not take the flags Xcode gives it, and the export stops at "Copy failed"). The certificate must be one whose
private key is in your keychain: the one Xcode makes by itself is held by Apple, and signs a requirement that
spells an accented name differently from the certificate's own, which Apple refuses as "Invalid Signature"
(the Organizer does the same). Make one from a signing request of your own (a distribution certificate and an
App Store profile named as in `Config/ExportOptions.plist`, at developer.apple.com), and keep its key. And
Xcode's saved login does not last for the command line: `make ios-ipa` exports the signed file for the
Transporter app, and `make ios-upload` with `IOS_API_KEY`, `IOS_API_ISSUER` and `IOS_API_KEY_FILE` (an App Store
Connect API key) sends it with no login at all.
