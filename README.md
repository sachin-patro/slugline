# Slugline

A quiet, modern screenwriting app for macOS. You type; the page formats itself.

- **Writes like Final Draft, saves like a text file.** Scripts are plain [Fountain](https://fountain.io) — open them anywhere. Export industry-format PDF and Final Draft (`.fdx`).
- **Return and Tab do almost everything.** `int.` becomes a scene heading. Tab starts a character cue; Return drops you into dialogue; Return again brings you back to action.
- **SmartType.** `int` Tab → pick a location → Tab → pick a time of day. Empty cues suggest whoever's likely to speak next. ↑↓ to choose, Tab/Return to accept.
- **Alternatives.** Select any word, line or paragraph and press ⌥⌘A to write another version in place. Flip between versions from the little `2/3` chip in the margin. Nothing is ever overwritten.
- **`??` — help that never writes for you.** Type two question marks anywhere for a handful of word options and a couple of questions to think about. Runs on Apple's on-device model (free, private), or Claude.
- **Script Notes.** Claude reads the whole draft like a screenwriting teacher: what's working, what isn't, and why — anchored to the exact lines. It never rewrites.
- **Structure.** Outline sidebar, index cards you can drag to reorder scenes, synopses on cards, page count and screen-time estimate.
- **Learn as you go.** The margin names the element you're in; click it for what it is, how to type it, and a craft tip. Help → Screenwriting Basics opens a tutorial screenplay.

## Requirements

- macOS 26 (Tahoe) or later, Xcode 26+
- Optional: Apple Intelligence turned on (for on-device `??` suggestions)
- Optional: a Claude API key from [console.anthropic.com](https://console.anthropic.com/settings/keys) (for Script Notes) — stored in your Keychain via Settings → AI

## Build & run

```sh
open Slugline.xcodeproj      # then ⌘R
# or
scripts/install.sh           # Release build → ~/Applications/Slugline.app
```

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). After adding or removing files, run `xcodegen`.

## Tests

```sh
cd Packages/SluglineKit && swift test   # parser, pagination, PDF/FDX, file format
scripts/selftest.sh                     # end-to-end: types a scene through the real editor
scripts/capture-onboarding.sh           # regenerate welcome-tour screenshots (light + dark)
```

`selftest.sh` launches a Debug build with `-SluglineSelfTest`, which drives the editor keystroke by keystroke, checks the results, and saves window snapshots to the app's sandbox container.

## Layout

```
Packages/SluglineKit/   Pure-Swift engine (no UI): Fountain parser, paginator,
                        PDF renderer, Final Draft import/export, file metadata
Slugline/
  App/                  App entry, menus, window layout, self-test
  Document/             ReferenceFileDocument (.fountain, imports .fdx)
  Editor/               NSTextView surface, styling, keystroke behavior
  Alternatives/         In-place alternative versions
  Structure/            Outline sidebar, index-card board, export
  AI/                   ?? assistant, Claude client, Script Notes
  Learn/                Element explanations
  Settings/             Preferences, API key
  Resources/            Courier Prime (OFL), tutorial, icon
```

## File format

Plain Fountain. Slugline-only extras (alternatives) are stored at the end of the file inside a Fountain *boneyard* comment (`/* slugline:v1 … */`), which every Fountain app ignores — so your scripts stay portable.

Courier Prime is © The Courier Prime Project Authors, licensed under the SIL Open Font License (`Slugline/Resources/Fonts/OFL.txt`).
