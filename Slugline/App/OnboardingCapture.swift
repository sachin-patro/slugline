#if DEBUG
import AppKit
import SluglineKit
import SwiftUI

/// Debug-only: `-SluglineCaptureOnboarding <dir>` stages each feature in the real editor and
/// writes light + dark screenshots for the welcome tour. `scripts/capture-onboarding.sh`
/// copies them into the asset catalog.
@MainActor
enum OnboardingCapture {
    static var outDir: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-SluglineCaptureOnboarding"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    static let demo = """
    INT. MAYA'S KITCHEN - NIGHT
    = Maya catches Leo in a lie.

    Rain hammers the window. MAYA (30s) stirs a pot she isn't watching.

    The door opens. LEO (40s), soaked, hovers in the doorway.

    MAYA
    (without looking up)
    You're late.

    LEO
    Traffic.

    MAYA
    On a Tuesday?

    Leo sets his keys down. Too carefully.

    EXT. HIGHWAY OVERPASS - NIGHT
    = Where Leo really was.

    Headlights smear across wet concrete. A car idles, engine ticking.

    INT. MAYA'S KITCHEN - LATER
    = The pot boils over. Neither of them moves.
    """

    static let size = NSSize(width: 720, height: 380)

    static func runIfRequested() {
        guard let out = outDir else { return }
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        Task {
            for (suffix, name) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
                NSApp.appearance = NSAppearance(named: name)
                await capture(suffix: suffix, appearance: NSAppearance(named: name)!, out: out)
            }
            try? "done".write(to: out.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
            for window in NSApp.windows { window.close() }
            NSApp.terminate(nil)
        }
    }

    private static func sleep(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    private static func findTextView() -> ScreenplayTextView? {
        func find(in view: NSView?) -> ScreenplayTextView? {
            guard let view else { return nil }
            if let tv = view as? ScreenplayTextView { return tv }
            for sub in view.subviews { if let f = find(in: sub) { return f } }
            return nil
        }
        return NSApp.windows.lazy.compactMap { find(in: $0.contentView) }.last
    }

    /// Opens a fresh document with `text` and returns its editor once laid out.
    private static func open(_ text: String) async -> EditorController? {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        NewDocumentSeed.openNew(with: text)
        await sleep(900)
        guard let window = NSApp.windows.first(where: { !before.contains(ObjectIdentifier($0)) && $0.isVisible }),
              let tv = findTextView(in: window) else { return nil }
        window.setContentSize(NSSize(width: 1040, height: 760))
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(tv)
        tv.editor?.typewriterScrolling = true
        await sleep(400)
        return tv.editor
    }

    private static func findTextView(in window: NSWindow) -> ScreenplayTextView? {
        func find(in view: NSView?) -> ScreenplayTextView? {
            guard let view else { return nil }
            if let tv = view as? ScreenplayTextView { return tv }
            for sub in view.subviews { if let f = find(in: sub) { return f } }
            return nil
        }
        return find(in: window.contentView)
    }

    /// A crop of the writing surface (text + margin adornments), `size` points, centered on the column.
    private static func crop(_ editor: EditorController, top: CGFloat, height: CGFloat = size.height, width: CGFloat = size.width,
                             left: CGFloat? = nil) -> NSImage {
        let tv = editor.textView
        let column = tv.textContainer?.size.width ?? 500
        // Leave room on the left for the element label in the margin.
        let x = left.map { tv.textContainerOrigin.x + $0 } ?? (tv.textContainerOrigin.x + column / 2 - width / 2 - 20)
        let rect = NSRect(x: x, y: top, width: width, height: height)
        tv.needsDisplay = true
        tv.displayIfNeeded()
        guard let rep = tv.bitmapImageRepForCachingDisplay(in: rect) else { return NSImage() }
        tv.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    private static func lineTop(_ editor: EditorController, of text: String) -> CGFloat {
        let loc = (editor.storage.string as NSString).range(of: text).location
        return editor.textView.lineRect(atCharacter: loc)?.minY ?? 0
    }

    private static func save(_ view: some View, _ name: String, suffix: String, appearance: NSAppearance, out: URL) {
        let content = view
            .frame(width: size.width, height: size.height)
            .clipped()
            .environment(\.colorScheme, appearance.name == .darkAqua ? .dark : .light)
            .environment(\.isStaticPreview, true)
        var data: Data?
        appearance.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            if let cg = renderer.cgImage {
                data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            }
        }
        try? data?.write(to: out.appendingPathComponent("\(name)-\(suffix).png"))
    }

    private static func paper(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: Typography.paper))
    }

    static func capture(suffix: String, appearance: NSAppearance, out: URL) async {
        // 1. Welcome: a page of script.
        guard let editor = await open(demo) else { return }
        let tv = editor.textView
        tv.window?.appearance = appearance
        tv.setSelectedRange(NSRange(location: (editor.storage.string as NSString).range(of: "On a Tuesday?").location + 13, length: 0))
        await sleep(300)
        save(paper(crop(editor, top: 40)), "OnboardingWelcome", suffix: suffix, appearance: appearance, out: out)

        // 2. Format: SmartType offering a location on a new heading.
        tv.setSelectedRange(NSRange(location: editor.storage.length, length: 0))
        tv.insertNewline(nil)
        for ch in "int" { tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        tv.insertTab(nil)
        editor.centerCaret()
        await sleep(600)
        tv.completion = editor.computeCompletion(keeping: nil)
        await sleep(200)
        let headingTop = (tv.lineRect(atCharacter: tv.selectedRange().location)?.minY ?? 600) - 200
        save(paper(crop(editor, top: headingTop)), "OnboardingFormat", suffix: suffix, appearance: appearance, out: out)

        // 3. Assist: the ?? popover over "late".
        let late = (editor.storage.string as NSString).range(of: "late.")
        tv.setSelectedRange(NSRange(location: late.location + 4, length: 0))
        editor.editingAlternative = nil
        await sleep(300)
        let assistTop = lineTop(editor, of: "The door opens") - 14
        let assistBackdrop = crop(editor, top: assistTop)
        let caretX = tv.caretRect(at: late.location + 4).minX
        let column = tv.textContainer?.size.width ?? 500
        let cropX = tv.textContainerOrigin.x + column / 2 - size.width / 2 - 20
        let caretY = (tv.lineRect(atCharacter: late.location)?.maxY ?? 0) - assistTop
        editor.assist.debugPreview(word: "late", suggestions: ["overdue", "back so late", "soaked through", "home at last", "finally here"],
                                   sparks: ["Does Maya want an apology — or an explanation?", "What is she not saying while she stirs?"])
        let assistComposite = ZStack(alignment: .topLeading) {
            paper(assistBackdrop)
            AssistView(assist: editor.assist)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
                .scaleEffect(0.84, anchor: .topLeading)
                .offset(x: max(10, min(caretX - cropX - 150, size.width - 300)), y: caretY - 2)
        }
        save(assistComposite, "OnboardingAssist", suffix: suffix, appearance: appearance, out: out)

        // 4. Alternatives: three versions of a line, the second one live.
        let ns = editor.storage.string as NSString
        let line = ns.range(of: "On a Tuesday?")
        editor.replace(line, with: "At midnight?")
        let newRange = NSRange(location: line.location, length: 12)
        editor.makeAlternative(range: newRange, variants: ["On a Tuesday?", "At midnight?", "In this rain?"], active: 1)
        tv.setSelectedRange(NSRange(location: newRange.location + 4, length: 0))
        editor.editingAlternative = editor.alternatives.id(at: newRange.location, in: editor.storage)
        await sleep(300)
        save(paper(crop(editor, top: lineTop(editor, of: "Rain hammers") - 10)), "OnboardingAlternatives", suffix: suffix, appearance: appearance, out: out)

        // 5. Cards.
        let scenes = FountainParser.parse(demo).scenes
        let cards = HStack(alignment: .top, spacing: 18) {
            ForEach(scenes) { scene in
                SceneCard(scene: scene, page: 1 + scene.index, isDropTarget: false, commitSynopsis: { _ in }, open: {})
                    .frame(width: 205, height: 170)
            }
        }
        .padding(.horizontal, 26)
        .frame(width: size.width, height: size.height)
        .background(Color(nsColor: Typography.paper))
        save(cards, "OnboardingCards", suffix: suffix, appearance: appearance, out: out)

        // 6. Script Notes beside the page.
        editor.coach.debugShow(sampleNotes)
        let notesComposite = HStack(spacing: 0) {
            Image(nsImage: crop(editor, top: lineTop(editor, of: "Rain hammers") - 10, width: size.width - 330, left: -24))
                .resizable()
                .frame(width: size.width - 330, height: size.height)
                .background(Color(nsColor: Typography.paper))
            Divider()
            NotesInspector(editor: editor, coach: editor.coach)
                .frame(width: 330, height: size.height, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        save(notesComposite, "OnboardingNotes", suffix: suffix, appearance: appearance, out: out)

        // 7. Learn: the margin label + its explanation.
        let you = (editor.storage.string as NSString).range(of: "You're")
        tv.setSelectedRange(NSRange(location: you.location + 2, length: 0))
        await sleep(300)
        let learnTop = lineTop(editor, of: "MAYA\n(without") - 120
        let labelY = (tv.lineRect(atCharacter: you.location)?.minY ?? 0) - learnTop
        let learnComposite = ZStack(alignment: .topLeading) {
            paper(crop(editor, top: learnTop))
            ElementGuideView(type: .dialogue)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
                .offset(x: size.width - 350, y: max(12, labelY - 120))
        }
        save(learnComposite, "OnboardingLearn", suffix: suffix, appearance: appearance, out: out)

        // Preview of the welcome window itself (for review, not shipped).
        for page in WelcomeView.pages.indices {
            let view = WelcomeView(page: page)
                .environment(\.colorScheme, appearance.name == .darkAqua ? .dark : .light)
                .environment(\.isStaticPreview, true)
            appearance.performAsCurrentDrawingAppearance {
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                if let cg = renderer.cgImage {
                    try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                        .write(to: out.appendingPathComponent("preview-welcome\(page)-\(suffix).PNG"))
                }
            }
        }

        editor.undoManager?.removeAllActions()
        tv.window?.close()
        await sleep(300)
    }

    static let sampleNotes = CoachController.Notes(
        overview: "A tense, economical opening: Maya and Leo's distrust lands in under a page. Next, let us see what Maya wants — not just what she suspects.",
        strengths: ["“On a Tuesday?” is an accusation disguised as a question."],
        notes: [
            CoachController.Note(
                title: "What does Maya want here?", category: "character",
                quote: "MAYA (30s) stirs a pot she isn't watching.",
                observation: "We feel her suspicion, but not her goal for this conversation. An audience leans in when a character wants something in the scene.",
                question: "What would Maya do if Leo told the truth?",
                principle: "Want vs. need — a scene runs on what a character is trying to get right now."),
        ])
}
#endif
