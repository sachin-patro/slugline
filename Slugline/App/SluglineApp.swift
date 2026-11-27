import SluglineKit
import SwiftUI

@main
struct SluglineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UserDefaults.standard.register(defaults: [Prefs.showWelcome: true])
    }

    private var showsWelcomeAtLaunch: Bool {
        #if DEBUG
        if SelfTest.isAutomated { return false }
        #endif
        return UserDefaults.standard.bool(forKey: Prefs.showWelcome)
    }

    var body: some Scene {
        DocumentGroup(newDocument: { ScreenplayDocument(body: NewDocumentSeed.take()) }) { file in
            ScriptWindow(document: file.document)
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 1100, height: 820)
        .commands { ScriptCommands() }

        Window("Welcome to Slugline", id: "welcome") {
            WelcomeView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .defaultPosition(.center)
        .defaultLaunchBehavior(showsWelcomeAtLaunch ? .presented : .suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
        }
    }
}

/// Lets "Help → Screenwriting Basics" (and first launch) open a new untitled document
/// pre-filled with the tutorial.
enum NewDocumentSeed {
    nonisolated(unsafe) private static var pending: String?

    nonisolated static func take() -> String {
        defer { pending = nil }
        return pending ?? ""
    }

    @MainActor
    static func openNew(with body: String) {
        pending = body
        NSDocumentController.shared.newDocument(nil)
    }

    static var tutorial: String {
        guard let url = Bundle.main.url(forResource: "Welcome", withExtension: "fountain"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Open straight to a page, not the Open panel macOS shows document apps by default.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        AppearancePreference.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Typography.registerFonts()
        #if DEBUG
        SelfTest.scheduleLaunchCheckIfRequested()
        if SelfTest.typeAndWaitRequested { SelfTest.runTypeAndWait() }
        if SelfTest.quitTestRequested {
            SelfTest.runQuitTest()
            return
        }
        if SelfTest.outDir != nil {
            SelfTest.runIfRequested()
            return
        }
        if OnboardingCapture.outDir != nil {
            OnboardingCapture.runIfRequested()
            return
        }
        #endif
        // The welcome window counts as "a window", so macOS skips the blank page; open it ourselves.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            AppDelegate.ensureDocumentWindow()
        }
        NotificationCenter.default.addObserver(forName: .sluglinePrefsChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppDelegate.applyPrefsToOpenEditors() }
        }
    }

    /// Make sure there's a page to write on.
    @MainActor
    static func ensureDocumentWindow() {
        if NSDocumentController.shared.documents.isEmpty {
            NewDocumentSeed.openNew(with: "")
        }
        // Keep the welcome tour in front of the page that just opened.
        NSApp.windows.first { $0.identifier?.rawValue.contains("welcome") == true || $0.title == "Welcome to Slugline" }?
            .orderFrontRegardless()
    }

    @MainActor
    static func applyPrefsToOpenEditors() {
        let d = UserDefaults.standard
        for window in NSApp.windows {
            guard let editor = (window.firstResponder as? ScreenplayTextView)?.editor ?? findEditor(in: window.contentView) else { continue }
            editor.setFontSize(CGFloat(d.double(forKey: Prefs.fontSize)))
            if editor.typewriterScrolling != d.bool(forKey: Prefs.typewriter) { editor.typewriterScrolling = d.bool(forKey: Prefs.typewriter) }
            if editor.focusMode != d.bool(forKey: Prefs.focusMode) { editor.focusMode = d.bool(forKey: Prefs.focusMode) }
            if editor.showsElementLabels != d.bool(forKey: Prefs.elementLabels) { editor.showsElementLabels = d.bool(forKey: Prefs.elementLabels) }
            if editor.showsPageBreaks != d.bool(forKey: Prefs.pageBreaks) { editor.showsPageBreaks = d.bool(forKey: Prefs.pageBreaks) }
        }
    }

    @MainActor
    private static func findEditor(in view: NSView?) -> EditorController? {
        guard let view else { return nil }
        if let tv = view as? ScreenplayTextView { return tv.editor }
        for sub in view.subviews {
            if let found = findEditor(in: sub) { return found }
        }
        return nil
    }
}

struct ScriptCommands: Commands {
    @FocusedValue(\.editor) private var editor
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppearancePreference.key) private var appearance = AppearancePreference.system.rawValue

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Export PDF…") { editor?.exportPDF() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(editor == nil)
            Button("Export Final Draft…") { editor?.exportFinalDraft() }
                .disabled(editor == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Print…") { editor?.printScript() }
                .keyboardShortcut("p")
                .disabled(editor == nil)
        }

        CommandMenu("Script") {
            Menu("Element") {
                elementButton("Scene Heading", .sceneHeading, "1")
                elementButton("Action", .action, "2")
                elementButton("Character", .character, "3")
                elementButton("Parenthetical", .parenthetical, "4")
                elementButton("Dialogue", .dialogue, "5")
                elementButton("Transition", .transition, "6")
                elementButton("Centered", .centered, "7")
                Divider()
                elementButton("Section", .section, nil)
                elementButton("Synopsis", .synopsis, nil)
                elementButton("Note", .note, nil)
                elementButton("Lyrics", .lyrics, nil)
            }
            Divider()
            Button("New Alternative") { editor?.newAlternative() }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button("Next Alternative") { editor?.cycleAlternative(1) }
                .keyboardShortcut("]", modifiers: [.command, .option])
            Button("Previous Alternative") { editor?.cycleAlternative(-1) }
                .keyboardShortcut("[", modifiers: [.command, .option])
            Button("Keep This Version Only") {
                if let editor, let id = editor.alternativeAtCaret { editor.keepOnlyCurrent(id) }
            }
            Divider()
            Button("Suggestions…") { editor.map { $0.assist.present(at: $0.textView.selectedRange().location) } }
                .keyboardShortcut("'", modifiers: .command)
            Button("Script Notes") { editor?.showsNotes.toggle() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandMenu("Format") {
            Button("Bold") { editor?.toggleEmphasis("**") }.keyboardShortcut("b")
            Button("Italic") { editor?.toggleEmphasis("*") }.keyboardShortcut("i")
            Button("Underline") { editor?.toggleEmphasis("_") }.keyboardShortcut("u")
            Divider()
            Button("Bigger") { editor.map { $0.setFontSize($0.metrics.fontSize + 1) } }.keyboardShortcut("+")
            Button("Smaller") { editor.map { $0.setFontSize($0.metrics.fontSize - 1) } }.keyboardShortcut("-")
            Button("Actual Size") { editor?.setFontSize(14) }.keyboardShortcut("0")
        }

        CommandGroup(before: .sidebar) {
            Button("Write") { editor?.mode = .write }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Cards") { editor?.mode = .board }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button(editor?.showsOutline == true ? "Hide Outline" : "Show Outline") { editor?.showsOutline.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
            Toggle("Focus Mode", isOn: binding(\.focusMode))
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Toggle("Typewriter Scrolling", isOn: binding(\.typewriterScrolling))
            Toggle("Element Names in Margin", isOn: binding(\.showsElementLabels))
            Toggle("Page Breaks", isOn: binding(\.showsPageBreaks))
            Picker("Appearance", selection: Binding(
                get: { appearance },
                set: { appearance = $0; AppearancePreference.apply() })) {
                ForEach(AppearancePreference.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Welcome to Slugline") { openWindow(id: "welcome") }
            Button("Screenwriting Basics") { NewDocumentSeed.openNew(with: NewDocumentSeed.tutorial) }
            Link("The Fountain Syntax", destination: URL(string: "https://fountain.io/syntax")!)
        }
    }

    private func elementButton(_ title: String, _ type: ElementType, _ key: Character?) -> some View {
        Group {
            if let key {
                Button(title) { editor?.setElement(type) }
                    .keyboardShortcut(KeyEquivalent(key), modifiers: .command)
            } else {
                Button(title) { editor?.setElement(type) }
            }
        }
        .disabled(editor == nil)
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<EditorController, Bool>) -> Binding<Bool> {
        Binding(
            get: { editor?[keyPath: keyPath] ?? false },
            set: { editor?[keyPath: keyPath] = $0 }
        )
    }
}
