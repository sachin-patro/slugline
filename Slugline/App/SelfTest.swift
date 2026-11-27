#if DEBUG
import AppKit
import SluglineKit
import SwiftUI

/// Debug-only end-to-end check: launch with `-SluglineSelfTest <outdir>` and the app
/// types a scene through the real editor, verifies the result, saves window snapshots
/// and quits. Used during development, never shipped.
@MainActor
enum SelfTest {
    /// Any automated run (self-test, quit test, launch check, screenshot capture).
    static var isAutomated: Bool {
        let args = ProcessInfo.processInfo.arguments
        return ["-SluglineSelfTest", "-SluglineQuitTest", "-SluglineCaptureOnboarding"].contains(where: args.contains)
    }

    static var outDir: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-SluglineSelfTest"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    private static var log: [String] = []
    private static var keepAlive: AnyObject?
    private static var failures = 0

    /// `-SluglineLaunchCheck <file>`: after a normal launch, record which windows are up.
    static func scheduleLaunchCheckIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-SluglineLaunchCheck"), i + 1 < args.count else { return }
        let file = URL(fileURLWithPath: args[i + 1])
        Task {
            try? await Task.sleep(for: .seconds(3))
            let windows = NSApp.windows.filter(\.isVisible).map { w -> String in
                let kind = w is NSOpenPanel ? "OpenPanel" : String(describing: Swift.type(of: w))
                let editor = find(in: w.contentView)?.editor
                let first = editor.map { String($0.storage.string.prefix(30)).replacingOccurrences(of: "\n", with: "⏎") } ?? "-"
                return "\(kind) title=\(w.title) editor=\(editor != nil) text=\(first)"
            }
            try? windows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    /// `-SluglineTypeAndWait`: open a page, type a little (leaving it edited), stay running.
    static var typeAndWaitRequested: Bool { ProcessInfo.processInfo.arguments.contains("-SluglineTypeAndWait") }

    static func runTypeAndWait() {
        if ProcessInfo.processInfo.arguments.contains("-SluglineBigDoc") {
            // ~100 pages: the tutorial, many times over.
            NewDocumentSeed.openNew(with: Array(repeating: NewDocumentSeed.tutorial, count: 45).joined(separator: "\n\n"))
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard let editor = findEditor() else { return }
            let tv = editor.textView
            tv.window?.makeFirstResponder(tv)
            let big = ProcessInfo.processInfo.arguments.contains("-SluglineBigDoc")
            if big {
                tv.setSelectedRange(NSRange(location: editor.storage.length / 2, length: 0))
                try? await Task.sleep(for: .seconds(1))
            }
            let script = big ? String(repeating: "The writer stares at the page and starts again. ", count: 12) : "int. kitchen - night\n\nRain hammers the window.\n\n"
            for ch in script {
                if ch == "\n" { tv.insertNewline(nil) } else { tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            }
        }
    }

    /// `-SluglineQuitTest`: open a window, then quit normally (checks for crash-on-quit).
    static var quitTestRequested: Bool { ProcessInfo.processInfo.arguments.contains("-SluglineQuitTest") }

    static func runQuitTest() {
        NewDocumentSeed.openNew(with: "")
        Task {
            try? await Task.sleep(for: .seconds(2))
            NSApp.terminate(nil)
        }
    }

    static func runIfRequested() {
        guard let out = outDir else { return }
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NewDocumentSeed.openNew(with: "")
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await run(out: out)
            let report = log.joined(separator: "\n") + "\n\(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")\n"
            try? report.write(to: out.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    private static func check(_ condition: Bool, _ message: String) {
        log.append((condition ? "ok   " : "FAIL ") + message)
        if !condition { failures += 1 }
        flush()
    }

    nonisolated private static func startWatchdog() -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { log.append("  ♥ main alive"); flush() }
            }
        }
        timer.resume()
        return timer
    }

    private static func flush() {
        guard let out = outDir else { return }
        try? log.joined(separator: "\n").write(to: out.appendingPathComponent("progress.txt"), atomically: true, encoding: .utf8)
    }

    private static func findEditor() -> EditorController? {
        for window in NSApp.windows {
            if let tv = find(in: window.contentView) { return tv.editor }
        }
        return nil
    }

    private static func find(in view: NSView?) -> ScreenplayTextView? {
        guard let view else { return nil }
        if let tv = view as? ScreenplayTextView { return tv }
        for sub in view.subviews { if let f = find(in: sub) { return f } }
        return nil
    }

    private static func type(_ tv: ScreenplayTextView, _ text: String) {
        for ch in text { tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    static func snapshot(_ window: NSWindow?, _ name: String, out: URL) {
        guard let view = window?.contentView?.superview ?? window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    private static var pauseCount = 0
    /// Real keystrokes close an undo group per event; emulate that between steps.
    private static func closeUndoGroup(_ editor: EditorController) {
        if let undo = editor.undoManager, undo.groupingLevel > 0 { undo.endUndoGrouping(); undo.beginUndoGrouping() }
    }

    private static func render(_ view: some View, _ name: String, out: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    private static func pause() async {
        pauseCount += 1
        let n = pauseCount
        log.append("  … pause \(n) start"); flush()
        try? await Task.sleep(for: .milliseconds(120))
        log.append("  … pause \(n) end"); flush()
    }

    static func run(out: URL) async {
        guard let editor = findEditor() else { check(false, "editor window opened"); return }
        let tv = editor.textView
        let window = tv.window
        tv.window?.makeKeyAndOrderFront(nil)
        keepAlive = startWatchdog()
        tv.window?.makeFirstResponder(tv)
        tv.window?.setContentSize(NSSize(width: 1100, height: 760))
        await pause()

        // Scene heading: lowercase prefix becomes a capitalized heading.
        type(tv, "int. kitchen - night")
        check(editor.storage.string == "INT. KITCHEN - NIGHT", "heading auto-capitalized: \(editor.storage.string)")
        check(editor.caretElement == .sceneHeading, "caret element is heading (\(editor.caretElement))")
        tv.insertNewline(nil)
        check(editor.storage.string.hasSuffix("NIGHT\n\n"), "Return after heading leaves a blank line")

        type(tv, "Rain hammers the window. Maya stirs a pot.")
        tv.insertNewline(nil)

        // Tab → character cue, auto-caps, Return → dialogue.
        tv.insertTab(nil)
        check(editor.caretElement == .character, "Tab on empty line → character (\(editor.caretElement))")
        type(tv, "maya")
        check(editor.storage.string.hasSuffix("MAYA"), "cue typed in capitals")
        tv.insertNewline(nil)
        check(editor.caretElement == .dialogue, "Return after cue → dialogue (\(editor.caretElement))")
        type(tv, "(")
        check(editor.storage.string.hasSuffix("()"), "( autopairs into a parenthetical")
        type(tv, "without looking up")
        tv.moveToEndOfLine(nil)
        tv.insertNewline(nil)
        type(tv, "You're late.")
        tv.insertNewline(nil)
        check(editor.caretElement == .action || editor.caretElement == .empty, "Return after dialogue → action (\(editor.caretElement))")

        tv.insertTab(nil)
        type(tv, "leo")
        tv.insertNewline(nil)
        type(tv, "Traffic.")
        tv.insertNewline(nil)

        // Ghost completion of a known name, from a lowercase start in action.
        type(tv, "ma")
        await pause()
        check(tv.completion?.kind == .characterFromAction && tv.completion?.current == "MAYA" && tv.completion?.ghostText == "ya",
              "SmartType offers MAYA from a lowercase start (\(String(describing: tv.completion)))")
        snapshot(tv.window, "1-ghost", out: out)
        tv.insertTab(nil)
        check(editor.storage.string.hasSuffix("\nMAYA"), "Tab accepts ghost → MAYA cue")
        tv.insertNewline(nil)
        type(tv, "Liar.")
        tv.insertNewline(nil)

        // SmartType heading flow: "int" → INT. → location list → " - " → time list.
        type(tv, "int")
        await pause()
        check(tv.completion?.kind == .headingPrefix && tv.completion?.items.first == "INT.", "int offers INT. (\(String(describing: tv.completion?.items)))")
        tv.insertTab(nil)
        await pause()
        check(editor.storage.string.hasSuffix("\nINT. "), "Tab → INT. ")
        check(tv.completion?.kind == .location && tv.completion?.items == ["KITCHEN"], "location list appears (\(String(describing: tv.completion?.items)))")
        type(tv, "ki")
        await pause()
        check(tv.completion?.ghostText == "TCHEN", "ghost previews the location (\(String(describing: tv.completion?.ghostText)))")
        snapshot(tv.window, "1b-location", out: out)
        tv.insertTab(nil)
        await pause()
        check(editor.storage.string.hasSuffix("INT. KITCHEN - "), "Tab chains to ' - '")
        check(tv.completion?.kind == .time && (tv.completion?.items.count ?? 0) >= 4, "time list appears (\(String(describing: tv.completion?.items)))")
        check(tv.completion?.items.first == "NIGHT", "times used in the script come first")
        tv.moveDown(nil)
        check(tv.completion?.current == "DAY", "↓ moves the selection (\(String(describing: tv.completion?.current)))")
        snapshot(tv.window, "1c-time", out: out)
        tv.insertNewline(nil)
        check(editor.storage.string.contains("INT. KITCHEN - DAY\n\n"), "Return accepts the time and moves on")
        type(tv, "Later. The pot has boiled over.")
        tv.insertNewline(nil)
        // Conversations alternate: after LEO then MAYA spoke in a scene, Tab suggests LEO.
        tv.insertTab(nil)
        type(tv, "LEO")
        tv.insertNewline(nil)
        type(tv, "Morning.")
        tv.insertNewline(nil)
        tv.insertTab(nil)
        type(tv, "MAYA")
        tv.insertNewline(nil)
        type(tv, "Is it?")
        tv.insertNewline(nil)
        tv.insertTab(nil)
        await pause()
        check(tv.completion?.kind == .character && tv.completion?.items.first == "LEO", "empty cue suggests the next speaker first (\(String(describing: tv.completion?.items)))")
        tv.insertNewline(nil)
        check(editor.caretElement == .dialogue && editor.storage.string.hasSuffix("LEO\n"), "Return accepts the cue and moves to dialogue")
        type(tv, "Yes.")
        await pause()

        let parsed = FountainParser.parse(editor.storage.string)
        check(parsed.scenes.count == 2, "two scenes parsed (\(parsed.scenes.count))")
        check(parsed.characters == ["MAYA", "LEO"], "characters MAYA, LEO (\(parsed.characters))")
        log.append("---- script ----\n" + editor.storage.string + "\n----")

        // Alternatives: select "late", make an alternative, type a new version.
        let ns = editor.storage.string as NSString
        let late = ns.range(of: "late")
        tv.setSelectedRange(late)
        editor.newAlternative()
        type(tv, "early, for once")
        let altRange = editor.alternatives.liveRanges(in: editor.storage).first?.range
        check(altRange.map { (editor.storage.string as NSString).substring(with: $0) } == "early, for once",
              "alternative tracks the new version (\(altRange.map { (editor.storage.string as NSString).substring(with: $0) } ?? "nil"))")
        type(tv, "!")
        await pause()
        closeUndoGroup(editor)
        editor.cycleAlternative(1)
        closeUndoGroup(editor)
        await pause()
        check(editor.storage.string.contains("You're late."), "switching back restores the original")
        editor.cycleAlternative(1)
        closeUndoGroup(editor)
        await pause()
        check(editor.storage.string.contains("You're early, for once!."), "switching again restores the edited version")
        // Undo goes back through the alternative switch.
        await pause()
        if let undo = editor.undoManager {
            var steps = 0
            while steps < 2, !editor.storage.string.contains("You're late."), undo.canUndo {
                undo.undo()
                steps += 1
            }
            check(editor.storage.string.contains("You're late."), "undo reverts the alternative switch")
            for _ in 0..<steps where undo.canRedo { undo.redo() }
            check(editor.storage.string.contains("early, for once!"), "redo re-applies it")
        } else {
            check(false, "undo manager available")
        }

        let records = editor.currentContent().metadata.alternatives
        check(records.count == 1 && records[0].variants == ["late", "early, for once!"], "alternative saved with both versions (\(records.map(\.variants)))")

        // A caps name typed in action (no Tab) + Return becomes a cue; an intro line stays action.
        tv.setSelectedRange(NSRange(location: editor.storage.length, length: 0))
        tv.insertNewline(nil)
        type(tv, "LEO (40s) appears in the doorway.")
        check(editor.caretElement == .action, "character intro stays action while typing (\(editor.caretElement))")
        check(editor.storage.string.hasSuffix("LEO (40s) appears in the doorway."), "intro line not re-capitalized")
        tv.insertNewline(nil)
        type(tv, "LEO")
        tv.insertNewline(nil)
        check(editor.caretElement == .dialogue, "caps name + Return → dialogue (\(editor.caretElement))")
        type(tv, "Smells good.")
        await pause()
        tv.setSelectedRange(NSRange(location: (editor.storage.string as NSString).range(of: "Liar").location, length: 0))
        await pause()
        snapshot(tv.window, "2-alternatives", out: out)
        log.append("chips: \(tv.chipRects.map(\.1)) bounds: \(tv.bounds) origin: \(tv.textContainerOrigin) visible: \(tv.visibleRect)")

        // What a background autosave would read matches the live editor.
        if let doc = editor.document {
            let background = await Task.detached { try? doc.snapshot(contentType: .fountain) }.value
            check(background?.body == editor.storage.string && background?.metadata.alternatives.count == 1,
                  "background save reads current content without blocking")
        }

        // Round trip through the file format.
        let content = editor.currentContent()
        let file = MetadataCodec.join(body: content.body, metadata: content.metadata)
        let (body, meta) = MetadataCodec.split(file)
        check(body == content.body && meta == content.metadata, "file format round-trips")

        // Scene reorder via the board model.
        editor.moveScene(from: 1, to: 0)
        let reordered = FountainParser.parse(editor.storage.string)
        check(reordered.scenes.first?.heading == "INT. KITCHEN - DAY", "scene moved to the top (\(reordered.scenes.map(\.heading)))")
        check(reordered.scenes.count == 2, "still two scenes after move")
        check(editor.alternatives.liveRanges(in: editor.storage).count == 1, "alternative survives a scene move")
        editor.setSynopsis("Maya catches Leo in a lie.", for: editor.parsed.scenes[1])
        check(editor.parsed.scenes[1].synopses == ["Maya catches Leo in a lie."], "synopsis written under heading")

        // Element cycling on a non-empty line.
        tv.setSelectedRange(NSRange(location: (editor.storage.string as NSString).range(of: "Later. The pot").location, length: 0))
        await pause()
        editor.setElement(.transition)
        check(editor.storage.string.contains("> LATER. THE POT HAS BOILED OVER."), "set element → forced transition")
        editor.undoManager?.undo()

        editor.showsOutline = true
        await pause()
        try? await Task.sleep(for: .milliseconds(600))
        tv.setSelectedRange(NSRange(location: 3, length: 0))
        snapshot(tv.window, "3-editor-outline", out: out)
        editor.mode = .board
        try? await Task.sleep(for: .milliseconds(600))
        let cards = HStack(alignment: .top, spacing: 18) {
            ForEach(editor.parsed.scenes) { scene in
                SceneCard(scene: scene, page: 1, isDropTarget: scene.index == 1, commitSynopsis: { _ in }, open: {})
                    .frame(width: 230)
            }
        }
        .padding(32)
        .background(Color(nsColor: Typography.paper))
        render(cards, "4-board", out: out)
        editor.mode = .write
        editor.showsNotes = true
        try? await Task.sleep(for: .milliseconds(600))
        render(NotesInspector(editor: editor, coach: editor.coach).frame(width: 340, height: 560), "5-notes", out: out)
        editor.assist.debugPreview(suggestions: ["melancholy", "hollow", "wrung out", "unmoored", "spent"],
                                   sparks: ["What does Maya want Leo to notice?", "Is she hiding the feeling or showing it?"])
        render(AssistView(assist: editor.assist).background(Color(nsColor: .windowBackgroundColor)), "6-assist", out: out)

        // Export.
        let pdf = PDFRenderer.render(Paginator.paginate(editor.parsed))
        try? pdf.write(to: out.appendingPathComponent("export.pdf"))
        check(pdf.count > 1000, "PDF export produced \(pdf.count) bytes")

        // Tutorial loads and parses.
        let tutorial = FountainParser.parse(NewDocumentSeed.tutorial)
        check(tutorial.scenes.count >= 4, "tutorial has scenes (\(tutorial.scenes.count))")
        editor.undoManager?.removeAllActions()

        // The tutorial, as a first-time writer sees it.
        NewDocumentSeed.openNew(with: NewDocumentSeed.tutorial)
        try? await Task.sleep(for: .seconds(1.2))
        if let tutorialEditor = NSApp.windows.compactMap({ find(in: $0.contentView) }).first(where: { $0.editor?.storage.string.hasPrefix("Title: Welcome") == true })?.editor {
            tutorialEditor.textView.window?.setContentSize(NSSize(width: 1100, height: 900))
            try? await Task.sleep(for: .milliseconds(500))
            snapshot(tutorialEditor.textView.window, "7-tutorial", out: out)
            let tv = tutorialEditor.textView
            let loc = (tutorialEditor.storage.string as NSString).range(of: "INT. YOUR DESK - CONTINUOUS").location
            tv.setSelectedRange(NSRange(location: loc, length: 0))
            tutorialEditor.centerCaret()
            try? await Task.sleep(for: .milliseconds(600))
            snapshot(tutorialEditor.textView.window, "8-tutorial-mid", out: out)
            check(tutorialEditor.pageCount >= 2, "tutorial paginates (\(tutorialEditor.pageCount) pages)")
        }

        // Typing stays fast in a feature-length script.
        NewDocumentSeed.openNew(with: Array(repeating: NewDocumentSeed.tutorial, count: 45).joined(separator: "\n\n"))
        try? await Task.sleep(for: .seconds(1.5))
        if let big = NSApp.windows.compactMap({ find(in: $0.contentView) }).first(where: { $0.editor?.storage.length ?? 0 > 50_000 })?.editor {
            let tv = big.textView
            tv.window?.makeFirstResponder(tv)
            let middle = (big.storage.string as NSString).range(of: "INT. THE CARD TABLE", options: .backwards).location
            tv.setSelectedRange(NSRange(location: middle, length: 0))
            let text = "The writer stares at the page and starts again. "
            let start = Date()
            type(tv, text)
            let perKey = Date().timeIntervalSince(start) / Double(text.count) * 1000
            log.append(String(format: "  big script: %d chars, %d pages, %.2f ms per keystroke", big.storage.length, big.pageCount, perKey))
            check(perKey < 12, String(format: "typing in a ~100-page script is fast (%.1f ms/key)", perKey))
        }
    }
}
#endif
