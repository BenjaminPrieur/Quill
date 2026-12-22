# Quill

A system-wide writing assistant for macOS. Quill checks the text field you are typing in, underlines mistakes, and fixes them in place. Everything runs on your Mac with Apple's on-device language model: no account, no server, nothing to install.

## Features

- **Underlines in any app**, including Chromium and Electron apps, that follow scrolling, edits and window moves
- **Hover card** with one-click fixes, dismiss, and add to dictionary
- **Corner button** with the suggestion count; drag it where you like, per app
- **Assistant** (⌘⇧G): review and accept everything, rewrite text or a selection, read its tone
- **Spelling and grammar** in English, French and the other languages Apple Intelligence supports
- **Clarity suggestions** for wordy sentences
- **Per-app off switch**, one-hour pause, personal dictionary, history and statistics

## Requirements

- macOS 26 or later
- Apple Intelligence turned on for grammar, clarity, rewrites and tone. Without it, Quill still checks spelling.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) to build from source: `brew install xcodegen`

## Building

Create `Config/Local.xcconfig` with your team, so the Accessibility permission survives rebuilds:

```
DEVELOPMENT_TEAM = XXXXXXXXXX
```

Then:

```bash
make run
```

Quill asks for Accessibility access on first launch. It never reads password fields, and never logs what you type.

## How it works

1. `FocusTracker` listens for focus, text and window changes in the frontmost app.
2. `AXWorker` reads the field on its own queue. For text positions it asks the field first, then the text nodes inside it: Chromium only answers on the nodes.
3. `Document` (QuillCore) splits the text into sentences and caches results per sentence, so an edit only rechecks one sentence.
4. `SpellEngine` answers at once with the system spellchecker. `WritingModel` then returns a corrected sentence, and `TextDiff` turns the difference into precise edits. The model never chooses positions, and `SuggestionBuilder` rejects answers that are not proofreading.
5. `OverlayController` draws the underlines, card, button and assistant in panels that never take focus.
6. `AXWorker.replace` checks that the text is still what the suggestion was made for, replaces it, and re-reads the field to confirm.

```
Packages/QuillCore/   Text logic with no UI, fully unit-tested
Quill/Accessibility/  Reading, geometry, focus tracking, replacing
Quill/Engine/         Spellchecker, language model, language detection
Quill/Assistant/      Coordinates everything for the focused field
Quill/Views/          Overlay, menu bar, history, onboarding
Quill/Settings/       Preferences
```

## Diagnostics

Quill logs problems to `~/Library/Logs/Quill/` and keeps 7 days: failed checks, edits an app refused, fields it could not read, and its own crashes. **Export Diagnostics…** in the menu saves the logs, crash reports and a summary as a zip. Nothing is sent anywhere. The logs name the app involved, never your text.

## Testing

```bash
cd Packages/QuillCore && swift test
```

Debug builds can be locked to one process with `QUILL_TARGET_PID=<pid>`, and write the underlined ranges and their positions to the file in `QUILL_REPORT`.

## License

MIT
