import SluglineKit
import SwiftUI

extension FocusedValues {
    @Entry var editor: EditorController?
}

extension EnvironmentValues {
    /// Rendering a picture of a view (tour screenshots): swap AppKit-backed controls for text.
    @Entry var isStaticPreview = false
}

/// The NSTextView-based writing surface, hosted in SwiftUI.
struct EditorSurface: NSViewRepresentable {
    let editor: EditorController

    func makeNSView(context: Context) -> NSScrollView {
        editor.scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}

/// One screenplay window: outline · page (or cards) · notes.
struct ScriptWindow: View {
    @ObservedObject var document: ScreenplayDocument
    @State private var editor: EditorController
    @State private var columns: NavigationSplitViewVisibility = .detailOnly
    @Environment(\.undoManager) private var undoManager

    init(document: ScreenplayDocument) {
        self.document = document
        _editor = State(wrappedValue: EditorController.controller(for: document))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            OutlineView(editor: editor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
        } detail: {
            ZStack(alignment: .bottom) {
                switch editor.mode {
                case .write:
                    EditorSurface(editor: editor)
                        .ignoresSafeArea(edges: .bottom)
                case .board:
                    BoardView(editor: editor)
                }
                StatusBar(editor: editor)
                    .padding(.bottom, 14)
            }
            .background(Color(nsColor: Typography.paper))
            .inspector(isPresented: $editor.showsNotes) {
                NotesInspector(editor: editor, coach: editor.coach)
                    .inspectorColumnWidth(min: 290, ideal: 340, max: 480)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Mode", selection: $editor.mode) {
                    ForEach(EditorController.Mode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help("Write the pages, or see your scenes as cards")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editor.showsNotes.toggle()
                } label: {
                    Label("Script Notes", systemImage: "text.bubble")
                }
                .help("Notes on your draft from Claude")
            }
        }
        .focusedSceneValue(\.editor, editor)
        .onAppear {
            editor.undoManagerProvider = { [weak undoManager] in undoManager }
            editor.focusTextView()
            columns = editor.showsOutline ? .all : .detailOnly
        }
        .onChange(of: undoManager) { _, manager in
            editor.undoManagerProvider = { [weak manager] in manager }
        }
        .onChange(of: columns) { _, value in
            editor.showsOutline = value != .detailOnly
        }
        .onChange(of: editor.showsOutline) { _, show in
            let target: NavigationSplitViewVisibility = show ? .all : .detailOnly
            if columns != target { withAnimation { columns = target } }
        }
    }
}

extension EditorController {
    /// One controller per document, even though SwiftUI may rebuild the view.
    static func controller(for document: ScreenplayDocument) -> EditorController {
        if let existing = document.source as? EditorController { return existing }
        let controller = EditorController(document: document)
        controller.showsOutline = false
        return controller
    }
}

/// A quiet line of facts at the bottom of the page. Fades away while you type.
struct StatusBar: View {
    let editor: EditorController

    var body: some View {
        HStack(spacing: 10) {
            if let scene = editor.currentScene {
                Text("Scene \(scene.index + 1) of \(editor.parsed.scenes.count)")
            }
            Text("Page \(editor.currentPage) of \(editor.pageCount)")
            Text("~\(editor.runtimeMinutes) min")
                .help("Screen time estimate: about one minute per page")
            Text("\(editor.wordCount.formatted()) words")
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .opacity(editor.isTyping ? 0 : 1)
        .animation(.easeInOut(duration: editor.isTyping ? 0.4 : 0.8), value: editor.isTyping)
        .allowsHitTesting(false)
    }
}
