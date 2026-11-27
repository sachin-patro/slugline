# Slugline — notes for Claude

Native macOS screenwriting app: SwiftUI + AppKit, macOS 26+, Swift 6 with **MainActor default isolation** in the app target. Built for someone learning screenwriting; the bar is "magical and elegant", not "feature-complete".

`PUNCHLIST.md` (gitignored, local only) is the shared to-do list with the user. **Read it at the start of a session**, and check items off / add notes as work lands.

## Product rules (non-negotiable)
- **AI never writes the script.** `??` offers single words/short phrases plus questions ("sparks"). Script Notes explains and asks; it never supplies replacement dialogue or action. Keep the prompts in `AI/AssistController.swift` and `AI/CoachController.swift` consistent with this. System text generation (inline predictions, Writing Tools) is deliberately disabled in the editor for the same reason.
- **Quiet, minimal UI.** Chrome stays hidden until needed. Prefer margin hints, ghost text and small popovers over panels and alerts.
- **Files stay portable Fountain.** Slugline-only data (alternatives) lives in a trailing boneyard comment via `MetadataCodec`. Never write anything another Fountain app would misread.
- Teach as you go: new features should explain themselves where they're used (margin label, element guide, welcome tour).

## Commands
```sh
xcodegen                                   # regenerate Slugline.xcodeproj after adding/removing files
open Slugline.xcodeproj                    # user runs with ⌘R
cd Packages/SluglineKit && swift test      # engine unit tests (parser, pagination, PDF/FDX, file format)
scripts/selftest.sh                        # end-to-end editor test; must print ALL PASSED
scripts/capture-onboarding.sh              # regenerate welcome-tour screenshots (light + dark)
scripts/install.sh                         # Release build → ~/Applications
```

## Repo map
```
Packages/SluglineKit/     UI-free engine: FountainParser, Paginator, PDFRenderer, FinalDraft, MetadataCodec
Slugline/App/             App entry + menus (SluglineApp), window layout (ScriptWindow), DEBUG harnesses
Slugline/Document/        ScreenplayDocument (ReferenceFileDocument; reads .fountain/.fdx, writes .fountain)
Slugline/Editor/          EditorController (+Typing), ScreenplayTextView, ScreenplayStyler, Typography
Slugline/Alternatives/    AlternativesStore + editor operations
Slugline/Structure/       Outline sidebar, Cards board, scene moves, export/print
Slugline/AI/              ?? assistant (on-device FoundationModels, Claude fallback), ClaudeClient, Script Notes
Slugline/Onboarding/      Welcome tour
Slugline/Learn/           Element explanations
Slugline/Settings/        Preferences, appearance, API key
project.yml               XcodeGen spec (source of truth for the Xcode project)
```

## Architecture
- **Ranges are UTF-16 `NSRange`s** everywhere (engine and app), matching `NSTextStorage`.
- `FountainParser.parse(_:cursorLine:)` reparses the whole document on each edit (fast paths keep it cheap). The cursor hint only makes the *empty line under a cue* read as dialogue. A caps line being typed stays action until Return decides (`smartNewline`).
- `EditorController` (one per window, created once per document via `controller(for:)`) owns a **TextKit 1** `NSTextView`. Edit pipeline: `shouldChangeTextIn` → storage `didProcessEditing` (accumulates edited range) → `textDidChange` → `afterEdit()` → reparse, restyle only changed lines, `publishContent()`, caret info, SmartType, pagination (debounced).
- Styling is attribute-only: never undoable, never dirties the document.
- **All programmatic text edits go through `EditorController.replace(...)`**, so they're undoable and flow through the pipeline. Use `replace(_:withAttributed:)` when the inserted text already carries correct alternative attributes (it skips the alternative fix-up).
- `overrides[line]` = element chosen with Tab or ⌘-number for the caret line; cleared when the caret leaves.
- Alternatives are tracked by the custom attribute `ScreenplayStyler.alternativeKey` (UUID string); `AlternativesStore` holds the variants. Model changes that must undo with the text use `setEntryUndoably`.
- SmartType (`computeCompletion` / `acceptCompletion` in `EditorController+Typing.swift`): heading prefix → location → " - " → time chaining; cue suggestions ordered by `likelySpeakers` (conversations alternate).
- Margin drawing (alternative chips, element label, page breaks, ghost text, SmartType list) lives in `AdornmentOverlay`. NSTextView clips its own `draw` to the text, so don't draw adornments in the text view.
- Claude API: raw HTTP in `AI/ClaudeClient.swift` (there's no Swift SDK). Model `claude-opus-5-5`, streaming, `output_config.format` JSON schema, server-side fallbacks with an automatic retry without them. The key lives in the Keychain only.

## Hard-won rules
- **Never block on the main thread from document saving.** `ScreenplayDocument.snapshot` may run on a background thread while the main thread waits for the save. That deadlock was the beach ball on app switch. Background saves read the copy the editor publishes (`publishContent()` after every change); only on the main thread may it read the live editor. Any new persisted state must be published too.
- **Typing budget: under 16 ms per keystroke** in a ~100-page script (the self-test measures it; currently ~9 ms in Debug). Anything run per keystroke must be O(changed lines) or very cheap O(n). SluglineKit is compiled with `-O` even in Debug for this reason.
- With MainActor default isolation, closures created inside main-actor code are main-actor isolated. Callbacks that run on other queues (dispatch timers, background APIs) must be created in a `nonisolated` function, or they crash with an isolation assertion.
- Objective-C exceptions thrown inside a main-queue Swift task (e.g. `substring(with:)` out of range) silently wedge the main queue. Guard ranges.

## Verifying UI (no screen-recording permission in the terminal)
- `scripts/selftest.sh` launches a Debug build with `-SluglineSelfTest <dir>`. `App/SelfTest.swift` types through the real editor keystroke by keystroke, asserts, and writes `report.txt` plus PNG snapshots. **Extend it whenever you add editor behavior.** Output lives in the app's sandbox container: `~/Library/Containers/app.slugline.Slugline/Data/tmp/selftest/`.
- Other DEBUG launch arguments: `-SluglineLaunchCheck <file>` (records which windows are open after launch), `-SluglineQuitTest`, `-SluglineTypeAndWait [-SluglineBigDoc]` (opens a page, types, stays open: use with `sample Slugline 3` to profile), `-SluglineCaptureOnboarding <dir>`.
- `cacheDisplay` captures AppKit views (the editor) but not SwiftUI content. `ImageRenderer` renders SwiftUI but not scroll views or AppKit-backed controls (TextField, Toggle, link buttons show as yellow boxes). Set `.environment(\.isStaticPreview, true)` to swap those for plain text when rendering.
- The app is sandboxed, so it can only write inside its container. Pass container paths to the DEBUG harnesses.
- After changing editor visuals, rerun `scripts/capture-onboarding.sh` so the welcome tour's screenshots match.

## Environment
- XcodeGen is installed via Homebrew; `project.yml` is the source of truth. Regenerate after adding files, and the user may need to click "Revert" in Xcode to reload.
- Ad-hoc code signing (no paid Apple Developer account yet). Expect Keychain access prompts after rebuilds.
- Apple's on-device model (FoundationModels) is available on the dev Mac.

## Working style
- Commit working checkpoints frequently and push to `origin/main` without asking. Each commit should build and pass the self-test.
- Copy tone: plain, warm, brief. Explain screenwriting conventions in a sentence a beginner would get.
