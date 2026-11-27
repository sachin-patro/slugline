# Slugline — notes for Claude

Native macOS screenwriting app (SwiftUI + AppKit, macOS 26, Swift 6 with MainActor default isolation).

## Product rules (non-negotiable)
- **The AI never writes the script.** `??` offers single words/short phrases + questions ("sparks"); Script Notes explains and asks, never supplies replacement dialogue/action. Keep prompts in `AI/AssistController.swift` and `AI/CoachController.swift` consistent with this.
- Quiet, minimal UI: chrome hidden until needed. Prefer margin hints and ghost text over panels.
- Files must stay valid, portable Fountain. Slugline extras go in the boneyard trailer (`MetadataCodec`).

## Architecture
- `Packages/SluglineKit`: UI-free engine. All text ranges are **UTF-16 `NSRange`s** to match `NSTextStorage`. `FountainParser.parse(_:cursorLine:)` — the cursor hint only makes the *empty line under a cue* read as dialogue; a caps line being typed stays action until Return.
- `EditorController` (one per window) owns a TextKit **1** `NSTextView` (`ScreenplayTextView`). Pipeline: `shouldChangeTextIn` → storage `didProcessEditing` (accumulates edited range) → `textDidChange` → `afterEdit()` → reparse + restyle only changed lines. Styling is attribute-only (never undoable, never dirties the doc).
- All programmatic text edits go through `EditorController.replace(...)` so they're undoable and flow through the pipeline. Use `replace(_:withAttributed:)` when the inserted text already carries the right alternative attributes.
- `overrides[line]` = element the writer chose with Tab/⌘-number for the caret line; cleared when the caret leaves.
- Alternatives are tracked by the custom attribute `ScreenplayStyler.alternativeKey` (UUID string) on the text; `AlternativesStore` holds the variants.
- Margin drawing (chips, element label, page breaks, ghost text) lives in `AdornmentOverlay` — NSTextView clips its own `draw` to the text, so don't draw adornments there.
- Claude API: raw HTTP in `AI/ClaudeClient.swift` (no Swift SDK). Model `claude-opus-5-5`, streaming, `output_config.format` JSON schema, server-side fallbacks with automatic retry without them. Key in Keychain only.

## Workflow
- `PUNCHLIST.md` (gitignored, local only) is the shared to-do list with the user. Read it at the start of a session and update it as items land.
- Regenerate the project after adding/removing files: `xcodegen`.
- `cd Packages/SluglineKit && swift test` for engine changes; `scripts/selftest.sh` for editor behavior (extend `App/SelfTest.swift` when adding editor features). The terminal lacks screen-recording permission; the self-test's snapshots are how to see the UI.
- Welcome tour screenshots are real captures: after changing editor visuals, run `scripts/capture-onboarding.sh` (stages scenes in `App/OnboardingCapture.swift`, writes light/dark PNGs into `Assets.xcassets/Onboarding`).
- Commit working checkpoints frequently and push.
