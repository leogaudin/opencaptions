---
title: "Editing captions"
description: "Fix words, retime captions on the timeline, move the caption on the picture, shift all the timing at once, and undo anything in the OpenCaptions editor."
sidebar:
  order: 2
---

# Editing captions

The editor has the **preview** (the video with the captions drawn over it), the **style panel** beside
it, and the **timeline** underneath. Every edit is saved a moment after the last one, and every edit
can be undone.

## Play, pause and step

| Action | How |
|---|---|
| Play or pause | **Space**, the play button, or a tap on the picture |
| Step one frame | **←** and **→** (not while typing in a field) |
| Mute | The speaker button |
| Seek | Click or drag on the ruler or either track of the timeline |

## Fix a word

Pause the video and **double-click** a word in the preview. Type the correction and press **Enter**.
**Esc** cancels. A few rules:

- A word is edited one at a time and keeps its timing.
- Spaces inside it stay, and it is still one word.
- Clearing the word and pressing Enter **deletes** it.

## Make a word stand out

While a word is open for editing, **Emphasize** (above the field on the web, a switch on the card in the
iPhone and Mac app) marks it to stand out: it is set larger than the rest of its line, in every look, on
the line's baseline. Press it again (or turn the switch off) to set it back. The mark is saved with the
word, as `"emphasis": true` in the [transcript](../reference/transcript-format.md), so it shows in the
export and in the other apps.

**Emphasize key words** (in the toolbar on the web, in the **⋯** menu of the app from version 1.10) does it for the whole
video: it marks the word that carries each sentence. It goes by how the word is said (louder, slower), how long and how
rare it is, and whether it is a figure or a name, so it works in any language. A sentence where nothing stands out is left
alone, and so is one with a word you marked yourself. **Undo** takes it back in one step.

## Keep clear of the apps' buttons

Instagram Reels, TikTok and YouTube Shorts lay their own text and buttons over a vertical video: a bar at
the top, the account name and description at the bottom, and a column of buttons at the right. Captions
placed there get covered. On a vertical video, the phone button next to the timeline's controls (in the
iPhone and Mac app, **Show where Reels, TikTok and Shorts put their buttons** in the **⋯** menu) shades
those areas over the preview, so you can move the captions clear of them. It only shows in the editor,
never in the saved video.

A new vertical video starts with its captions already clear of them: their middle at two thirds of the way
down (`position_y` 0.66) instead of the default 0.84. Picking another look never moves them.

## Replace a word everywhere

A name or a term the transcription got wrong is usually wrong every time it is said. **Replace words**
in the toolbar (in the iPhone app, the **⋯** menu) puts it right everywhere in one go:

- Type the word, or a few words, as the captions have them, and what they should be. The punctuation
  around a word does not matter, nor do capitals unless you tick **Match case**. The count of places, and
  the first few with the words around them, show as you type.
- Each new word keeps the timing of the word it replaces, and its punctuation: replacing "jon" with
  "John" turns "Jon," into "John,". Fewer words than you find join into one spanning them ("fun guys" to
  "fungi"); more join the last word, which stays one word.
- Replacing with nothing removes the words, a filler word everywhere for instance.
- It is one step, which **Undo** takes back.

## Translate the captions

In the iPhone, iPad and Mac app, from version 1.10. **Translate captions**, in the **⋯** menu, makes a copy of the
project with its captions in the language you pick, with the same video, look and place. The original stays as it is, so
one video can have a version for each language.

- Apple's translation does it on your device. The first time you use a language, the system offers to download it.
- Each sentence is translated whole and keeps its time in the video. Inside it, the words share that time by their
  length, since a translation has other words, in another order, than the ones said.
- Read it before you post, and fix a word as in any other project: the translation is automatic.

## Move the caption

While the video is paused, drag the caption block in the preview. It is pulled towards the centre lines
of the picture, and towards a margin on each side, the top and the bottom (its edge goes to the margin, its
middle to the centre); a thin guide appears when it is on one. Where you drop it is the position
for every caption.

## Retime on the timeline

The timeline has a ruler, a video track and a caption track, with the playhead across them. Each block of
the caption track is one caption line.

- **Select** a block, then drag one of its **edges** to change when it starts or ends. If it touches the
  next caption, that caption's edge is pushed along, down to a minimum length.
- **Zoom** with Ctrl or ⌘ and the mouse wheel, or pinch on a trackpad. The zoom buttons centre on the
  playhead, and **Fit** shows the whole video.

How many words share a line is the **Words per line** setting in the Text tab: the most a line holds. A
line also ends where the speaker paused, so words said minutes apart never share a caption, and where a
sentence ends, so a new sentence starts a new caption. In between, the words are shared out evenly ("two
words, two words" rather than "three words, one"), and a line ends on a comma when one is a word away.

## Shift all the captions

If the captions are all a little early or late against the audio, use **Timing** in the style panel.
One setting moves every caption together, in milliseconds (positive is later), and both the preview and
the export use it.

## Undo and redo

**Ctrl or ⌘ + Z** undoes, **Shift + Ctrl or ⌘ + Z** redoes. The buttons beside the zoom do the same. Each
step puts back the transcript, the style and the timing offset together, and a run of the same
change made close together (a slider, a drag of an edge) counts as one step.

## Edit as text, and import subtitles

For what the controls do not do yet, such as splitting or merging captions or retiming many words
at once, **Edit transcript as text** opens the transcript as JSON, one word to a line. Applying it
checks the text first and names the segment and word that are wrong.

The same dialog **imports subtitles**: pick an SRT or WebVTT file (with or without per-word times) or an
OpenCaptions JSON export. It is turned into the transcript text for you to look over before you apply it,
as one undoable step. A new project can start from a subtitle file too, with no transcription: **Use a
subtitles file** on its second step. The format is described in
[Transcript format](../reference/transcript-format.md).

## Autosave

There is no Save button. A change is saved 800 ms after the last one, and the indicator in the editor
shows when it has landed.
