# App Review notes

The notes sent to App Review with each version (App Review Information, "Notes"). They describe the
app as a reviewer meets it, and stay in line with `Entitlements.swift` and the Pro screen. No sign-in
is needed, so the sign-in fields stay empty.

---

OpenCaptions adds animated, word-by-word captions to a video. It has no accounts and nothing to sign in to.

HOW TO TRY IT
1. Tap + on the Projects screen and pick any video with speech from Photos.
2. Tap Transcribe and choose the spoken language. On iOS 26, in the languages Apple's on-device speech model covers, tap Transcribe again: the only download is Apple's own, for the language. "Choose another model", or Next on earlier systems and in other languages, leads to the choice of a speech model. Speech recognition runs on the device. The first time another model is used, the app downloads it (by default "Parakeet Ultra", about 632 MB; a smaller one, about 217 MB, can be chosen in Settings), so an internet connection is required once, and Wi-Fi is advisable.
3. Pick a look in the style sheet, move the caption on the video, tap a word to correct it, and use Save to export the captioned video to Photos.

IN-APP PURCHASE
"OpenCaptions Pro" is a single non-consumable purchase (product ID org.leogaudin.opencaptions.pro). The app is fully usable without it: free users can transcribe, caption, and save up to 1080p at 30 fps (with a small mark in the corner), with five styles. Pro unlocks the other styles, saving above 1080p or above 30 fps, keeping HDR and saving without the mark.
You can reach the purchase screen from Settings (the first row, "OpenCaptions Pro", then "Unlock Pro"), or by tapping anything marked as Pro: the label on the video or the Save sheet while a Pro style is on, a locked size, frame rate or HDR choice in the Save sheet. "Restore purchases" is on the same screen.

OPTIONAL FEATURE YOU CAN IGNORE
Settings has an optional "Where to transcribe" section for people who run their own OpenCaptions server (the app is open source, AGPL-3.0). It is not needed for any feature, and the local network permission exists only for that option.

WHAT IS NEW IN 1.11
Every caption style can now be tried on a video without Pro. While a Pro style is on, the video says "Trying a Pro style", and saving asks for Pro: the Save sheet shows "Unlock Pro" in place of Save until a free style is chosen. With a free style, saving works as before, with the small mark. You can also tap the mark on the video to see what Pro adds.
The first captions can use Apple's on-device speech model, as described above.

THIRD-PARTY AI AND FACE DATA
No third-party AI service is built into the app. Transcription runs on the device, with open speech models downloaded once from Hugging Face and then used offline, or Apple's on-device speech model. The app collects no face data: it has no face detection or recognition, and does not use the camera, ARKit or Face ID. The privacy policy covers both, under "Face data" and "Third-party AI".

NETWORK AND PRIVACY
No account, no analytics, no tracking, and videos and transcripts stay on the device. The app contacts the internet only to download the speech model once and, when a style uses a font that is not built in, to fetch that font from Google Fonts. The privacy policy is at https://github.com/leogaudin/opencaptions/blob/main/PRIVACY.md. The app uses only standard encryption provided by the system (ITSAppUsesNonExemptEncryption is set to NO).

Source code: https://github.com/leogaudin/opencaptions

---
