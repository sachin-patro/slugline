import AppKit
import Observation
import SluglineKit
import SwiftUI

/// One per open screenplay window. Owns the text system and everything derived from it:
/// the parsed structure, pagination, alternatives, and the AI helpers.
@MainActor
@Observable
final class EditorController: NSObject, ScriptContentSource {
    enum Mode: String, CaseIterable, Identifiable {
        case write, board
        var id: String { rawValue }
        var title: String { self == .write ? "Write" : "Cards" }
        var symbol: String { self == .write ? "text.alignleft" : "rectangle.grid.2x2" }
    }

    // MARK: Text system (not observed)

    @ObservationIgnored let textView: ScreenplayTextView
    @ObservationIgnored let scrollView: NSScrollView
    @ObservationIgnored var storage: NSTextStorage { textView.textStorage! }
    @ObservationIgnored weak var document: ScreenplayDocument?
    /// The document's undo manager, provided by SwiftUI.
    @ObservationIgnored var undoManagerProvider: (() -> UndoManager?)?
    var undoManager: UndoManager? { undoManagerProvider?() ?? textView.window?.undoManager }

    // MARK: Observed state

    private(set) var parsed: ParsedScript = .empty
    private(set) var paginated: PaginatedScript?
    private(set) var caretLine = 0
    private(set) var caretElement: ElementType = .action
    private(set) var pageStarts: [(page: Int, location: Int)] = []
    var mode: Mode = .write {
        didSet { if mode == .write { focusTextView() } }
    }
    var showsOutline = true
    var showsNotes = false
    /// True while the writer is mid-burst; quiet chrome fades out.
    private(set) var isTyping = false
    @ObservationIgnored private var typingTask: Task<Void, Never>?
    var editingAlternative: UUID? {
        didSet { if editingAlternative != oldValue { textView.needsDisplay = true } }
    }
    let alternatives = AlternativesStore()
    @ObservationIgnored var assist: AssistController!
    @ObservationIgnored var coach: CoachController!

    // Preferences (mirrored to UserDefaults).
    var metrics: EditorMetrics {
        didSet { if metrics != oldValue { applyMetrics() } }
    }
    var focusMode: Bool { didSet { UserDefaults.standard.set(focusMode, forKey: Prefs.focusMode); applyFocus() } }
    var typewriterScrolling: Bool { didSet { UserDefaults.standard.set(typewriterScrolling, forKey: Prefs.typewriter); textView.overscrollChanged() } }
    var showsElementLabels: Bool { didSet { UserDefaults.standard.set(showsElementLabels, forKey: Prefs.elementLabels); textView.needsDisplay = true } }
    var showsPageBreaks: Bool { didSet { UserDefaults.standard.set(showsPageBreaks, forKey: Prefs.pageBreaks); textView.needsDisplay = true } }

    /// Element overrides for empty lines (e.g. Tab pressed to start a character cue).
    @ObservationIgnored var overrides: [Int: ElementType] = [:]

    // MARK: Edit bookkeeping

    @ObservationIgnored private var pendingAlternative: (range: NSRange, replacementLength: Int, id: UUID?)?
    /// Set when inserting attributed text whose alternative attributes are already right.
    @ObservationIgnored private var preserveAlternativeAttributes = false
    @ObservationIgnored private var editInProgress = false
    @ObservationIgnored private var accumulatedEdit: NSRange?
    @ObservationIgnored private var ghostSuppressed = false
    @ObservationIgnored private var paginationTask: Task<Void, Never>?
    @ObservationIgnored private var lastStyledCaretLine = -1

    // MARK: Init

    init(document: ScreenplayDocument) {
        Typography.registerFonts()
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Prefs.fontSize: 14.0, Prefs.typewriter: true, Prefs.focusMode: false,
                                     Prefs.elementLabels: true, Prefs.pageBreaks: true])
        let initialMetrics = EditorMetrics(fontSize: CGFloat(defaults.double(forKey: Prefs.fontSize)))
        metrics = initialMetrics
        focusMode = defaults.bool(forKey: Prefs.focusMode)
        typewriterScrolling = defaults.bool(forKey: Prefs.typewriter)
        showsElementLabels = defaults.bool(forKey: Prefs.elementLabels)
        showsPageBreaks = defaults.bool(forKey: Prefs.pageBreaks)

        let storage = NSTextStorage(string: document.initialBody)
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(containerSize: NSSize(width: initialMetrics.columnWidth, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)

        let tv = ScreenplayTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 600), textContainer: container)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        // No system text generation in a script: Apple's inline predictions and Writing Tools
        // would write for the writer (Slugline's rule is that AI never does). They also
        // re-analyze the whole document whenever the window activates, which stalls long scripts.
        tv.inlinePredictionType = .no
        tv.isAutomaticTextCompletionEnabled = false
        tv.writingToolsBehavior = .none
        tv.mathExpressionCompletionType = .no
        tv.isAutomaticDataDetectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.drawsBackground = true
        tv.backgroundColor = Typography.paper
        tv.insertionPointColor = .controlAccentColor
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: ScreenplayTextView.marginForLabels, height: 56)
        tv.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        textView = tv

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Typography.paper
        scroll.scrollerStyle = .overlay
        scrollView = scroll

        self.document = document
        super.init()

        assist = AssistController(editor: self)
        coach = CoachController(editor: self)
        tv.editor = self
        tv.delegate = self
        storage.delegate = self
        document.source = self

        alternatives.load(document.initialMetadata.alternatives, into: storage)
        document.publish(body: document.initialBody, metadata: document.initialMetadata)
        parsed = FountainParser.parse(storage.string, cursorLine: 0)
        ScreenplayStyler.style(lines: parsed.lines.indices, in: parsed, storage: storage, metrics: metrics, overrides: [:])
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        updateCaretInfo()
        schedulePagination(immediately: true)
    }

    func currentContent() -> (body: String, metadata: DocumentMetadata) {
        (storage.string, DocumentMetadata(alternatives: alternatives.records(from: storage)))
    }

    /// Hand the document a copy of the current content so background saves never block.
    func publishContent() {
        let content = currentContent()
        document?.publish(body: content.body, metadata: content.metadata)
    }

    func focusTextView() {
        DispatchQueue.main.async { [textView] in
            textView.window?.makeFirstResponder(textView)
        }
    }

    // MARK: Derived info

    var caretLineStart: Int? {
        parsed.lines.indices.contains(caretLine) ? parsed.lines[caretLine].range.location : nil
    }

    var currentScene: ScriptScene? { parsed.scene(containingLine: caretLine) }

    var currentPage: Int { paginated?.page(forLine: caretLine) ?? 1 }

    var pageCount: Int { max(paginated?.pageCount ?? 1, 1) }

    /// Rough screen time: one page ≈ one minute.
    var runtimeMinutes: Int {
        guard let paginated, let last = paginated.pages.last else { return 0 }
        let fraction = Double(last.lines.count) / Double(Paginator.linesPerPage)
        return max(Int((Double(paginated.pageCount - 1) + fraction).rounded()), parsed.lines.contains { $0.type.isPrintable } ? 1 : 0)
    }

    var wordCount: Int {
        parsed.lines.filter { $0.type.isPrintable }.reduce(0) { $0 + $1.displayText.split(whereSeparator: \.isWhitespace).count }
    }

    var title: String {
        parsed.title.map { InlineMarkup.printable($0).string } ?? windowTitle ?? "Untitled"
    }

    func text(in range: NSRange) -> String {
        (storage.string as NSString).substring(with: range)
    }

    // MARK: Parsing & styling pipeline

    /// Counts newlines before `location`.
    func lineNumber(at location: Int) -> Int {
        let ns = storage.string as NSString
        let limit = min(max(location, 0), ns.length)
        var count = 0
        var search = NSRange(location: 0, length: limit)
        while search.length > 0 {
            let found = ns.range(of: "\n", options: .literal, range: search)
            guard found.location != NSNotFound else { break }
            count += 1
            let next = found.location + 1
            search = NSRange(location: next, length: limit - next)
        }
        return count
    }

    private func reparse(editedRange: NSRange?) {
        let old = parsed
        let caret = textView.selectedRange().location
        let line = lineNumber(at: caret)
        let new = FountainParser.parse(storage.string, cursorLine: line)
        var toStyle = IndexSet()

        if let edited = editedRange, !new.lines.isEmpty {
            let startLine = new.lineIndex(containing: edited.location) ?? 0
            let endLine = new.lineIndex(containing: edited.location + edited.length) ?? startLine
            let delta = new.lines.count - old.lines.count
            toStyle.insert(integersIn: max(0, startLine - 1)...min(new.lines.count - 1, endLine + 1))
            for i in new.lines.indices {
                let oldIndex: Int? = i < startLine ? i : (i > endLine ? i - delta : nil)
                if let oi = oldIndex, oi >= 0, oi < old.lines.count, old.lines[oi].type == new.lines[i].type { continue }
                toStyle.insert(i)
            }
        } else {
            for i in new.lines.indices where i >= old.lines.count || old.lines[i].type != new.lines[i].type {
                toStyle.insert(i)
            }
        }

        // Overrides only live on the caret's own line.
        let staleOverrides = overrides.keys.filter { $0 != line || $0 >= new.lines.count }
        for key in staleOverrides {
            overrides[key] = nil
            if key < new.lines.count { toStyle.insert(key) }
        }
        if lastStyledCaretLine >= 0, lastStyledCaretLine < new.lines.count { toStyle.insert(lastStyledCaretLine) }
        if line < new.lines.count { toStyle.insert(line) }
        lastStyledCaretLine = line

        parsed = new
        restyle(toStyle)
    }

    func restyle(_ lines: IndexSet) {
        guard !lines.isEmpty else { return }
        storage.beginEditing()
        ScreenplayStyler.style(lines: lines, in: parsed, storage: storage, metrics: metrics, overrides: overrides)
        storage.endEditing()
    }

    func restyleAll() {
        restyle(IndexSet(integersIn: parsed.lines.indices))
    }

    private func applyMetrics() {
        UserDefaults.standard.set(Double(metrics.fontSize), forKey: Prefs.fontSize)
        textView.textContainer?.size = NSSize(width: metrics.columnWidth, height: .greatestFiniteMagnitude)
        restyleAll()
        textView.centerColumn()
        updateCaretInfo()
    }

    func setFontSize(_ size: CGFloat) {
        metrics = EditorMetrics(fontSize: min(max(size, 10), 28))
    }

    /// Called after any change to the characters.
    private func afterEdit() {
        let edited = accumulatedEdit
        accumulatedEdit = nil
        let isUndoRedo = undoManager?.isUndoing == true || undoManager?.isRedoing == true
        if let p = pendingAlternative, !isUndoRedo, !preserveAlternativeAttributes {
            let inserted = NSRange(location: p.range.location, length: p.replacementLength)
            if inserted.length > 0, inserted.location + inserted.length <= storage.length {
                storage.beginEditing()
                if let id = p.id {
                    storage.addAttribute(AlternativesStore.key, value: id.uuidString, range: inserted)
                } else {
                    storage.removeAttribute(AlternativesStore.key, range: inserted)
                }
                storage.endEditing()
            }
        }
        pendingAlternative = nil
        preserveAlternativeAttributes = false
        editInProgress = false
        ghostSuppressed = false

        reparse(editedRange: edited)
        if let id = editingAlternative, let r = alternatives.range(of: id, in: storage) {
            alternatives.syncActive(id, liveText: text(in: r))
        }
        publishContent()
        updateCaretInfo()
        schedulePagination()
        typewriterScroll()
        textView.needsDisplay = true
        markTyping()
    }

    private func markTyping() {
        if !isTyping { isTyping = true }
        typingTask?.cancel()
        typingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.isTyping = false
        }
    }

    private func selectionChanged() {
        guard !editInProgress else { return }
        let caret = textView.selectedRange().location
        let line = parsed.lineIndex(containing: caret) ?? 0
        if line != caretLine || line != lastStyledCaretLine {
            reparse(editedRange: nil)
        }
        updateEditingAlternative(caretMoved: true)
        updateCaretInfo()
        textView.needsDisplay = true
    }

    func updateCaretInfo() {
        let sel = textView.selectedRange()
        let line = min(parsed.lineIndex(containing: sel.location) ?? 0, max(parsed.lines.count - 1, 0))
        caretLine = line
        if parsed.lines.indices.contains(line) {
            let l = parsed.lines[line]
            caretElement = overrides[line] ?? l.type
        } else {
            caretElement = .action
        }
        // Typing attributes follow the caret's element (this also positions the caret
        // correctly on an empty last line).
        var attrs = ScreenplayStyler.typingAttributes(for: caretElement, metrics: metrics)
        if let id = editingAlternative, sel.length == 0,
           let r = alternatives.range(of: id, in: storage), sel.location >= r.location, sel.location <= r.location + r.length {
            attrs[AlternativesStore.key] = id.uuidString
        }
        textView.typingAttributes = attrs
        updateGhost()
        applyFocus()
    }

    private func updateEditingAlternative(caretMoved: Bool) {
        let sel = textView.selectedRange()
        if sel.length > 0 {
            let a = alternatives.id(at: sel.location, in: storage)
            let b = alternatives.id(at: sel.location + sel.length - 1, in: storage)
            editingAlternative = (a == b) ? a : nil
            return
        }
        let before = alternatives.id(at: sel.location - 1, in: storage)
        let after = alternatives.id(at: sel.location, in: storage)
        if let before, before == after {
            editingAlternative = before
        } else if caretMoved {
            editingAlternative = nil
        }
    }

    /// Which alternative (if any) an edit of `affected` belongs to.
    private func alternative(forEditOf affected: NSRange) -> UUID? {
        let before = alternatives.id(at: affected.location - 1, in: storage)
        let at = alternatives.id(at: affected.location, in: storage)
        if affected.length > 0 {
            let end = alternatives.id(at: affected.location + affected.length - 1, in: storage)
            if let at, at == end { return at }
            if let e = editingAlternative, at == e || end == e { return e }
            return nil
        }
        if let before, before == at { return before }
        if let e = editingAlternative, before == e || at == e { return e }
        return nil
    }

    // MARK: Pagination

    func schedulePagination(immediately: Bool = false) {
        paginationTask?.cancel()
        paginationTask = Task { [weak self] in
            if !immediately { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled, let self else { return }
            let result = Paginator.paginate(self.parsed)
            self.paginated = result
            var firstLineOfPage: [Int: Int] = [:]
            for (line, page) in result.pageForLine where page > 1 {
                if let existing = firstLineOfPage[page], existing <= line { continue }
                firstLineOfPage[page] = line
            }
            self.pageStarts = firstLineOfPage.sorted { $0.key < $1.key }.compactMap { page, line in
                self.parsed.lines.indices.contains(line) ? (page, self.parsed.lines[line].range.location) : nil
            }
            self.textView.needsDisplay = true
        }
    }

    // MARK: Focus & typewriter

    func applyFocus() {
        guard let lm = textView.layoutManager else { return }
        let all = NSRange(location: 0, length: storage.length)
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        guard focusMode, let block = currentBlockRange() else { return }
        let dim = NSColor.textColor.withAlphaComponent(0.22)
        if block.location > 0 {
            lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: NSRange(location: 0, length: block.location))
        }
        let end = block.location + block.length
        if end < storage.length {
            lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: NSRange(location: end, length: storage.length - end))
        }
    }

    /// The paragraph / dialogue block around the caret.
    func currentBlockRange() -> NSRange? {
        guard parsed.lines.indices.contains(caretLine) else { return nil }
        var first = caretLine
        var last = caretLine
        while first > 0, parsed.lines[first - 1].range.length > 0, parsed.lines[first - 1].type != .empty { first -= 1 }
        while last + 1 < parsed.lines.count, parsed.lines[last + 1].range.length > 0, parsed.lines[last + 1].type != .empty { last += 1 }
        let start = parsed.lines[first].range.location
        let endLine = parsed.lines[last].range
        return NSRange(location: start, length: endLine.location + endLine.length - start)
    }

    func typewriterScroll() {
        guard typewriterScrolling, let rect = textView.lineRect(atCharacter: textView.selectedRange().location) else {
            textView.scrollRangeToVisible(textView.selectedRange())
            return
        }
        let clip = scrollView.contentView
        let visible = clip.bounds
        let target = rect.midY - visible.height * 0.42
        let maxY = max(textView.frame.height - visible.height, 0)
        let y = min(max(target, 0), maxY)
        guard abs(visible.origin.y - y) > 2 else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(NSPoint(x: visible.origin.x, y: y))
        }
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Programmatic edits (undoable)

    /// Replace text through the text view so it's undoable and flows through the pipeline.
    func replace(_ range: NSRange, with string: String, select: NSRange? = nil) {
        guard textView.shouldChangeText(in: range, replacementString: string) else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: NSAttributedString(string: string, attributes: textView.typingAttributes))
        storage.endEditing()
        if let select { textView.setSelectedRange(select) }
        textView.didChangeText()
    }

    func replace(_ range: NSRange, withAttributed string: NSAttributedString, select: NSRange? = nil) {
        guard textView.shouldChangeText(in: range, replacementString: string.string) else { return }
        preserveAlternativeAttributes = true
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: string)
        storage.endEditing()
        if let select { textView.setSelectedRange(select) }
        textView.didChangeText()
    }

    func suppressGhostOnce() {
        ghostSuppressed = true
    }

    func escapePressed() {
        if editingAlternative != nil {
            editingAlternative = nil
        }
    }

    // MARK: SmartType

    func updateGhost() {
        textView.completion = ghostSuppressed ? nil : computeCompletion(keeping: textView.completion)
    }
}

// MARK: - Delegates

extension EditorController: NSTextViewDelegate {
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacementString else { return true }
        editInProgress = true
        pendingAlternative = (affectedCharRange, (replacementString as NSString).length, alternative(forEditOf: affectedCharRange))
        return true
    }

    func textDidChange(_ notification: Notification) {
        afterEdit()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        selectionChanged()
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        undoManagerProvider?()
    }

    func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        menu
    }
}

extension EditorController: @preconcurrency NSTextStorageDelegate {
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        if let acc = accumulatedEdit {
            var shifted = acc
            if editedRange.location <= acc.location + acc.length {
                shifted.length = max(0, shifted.length + delta)
            }
            accumulatedEdit = NSUnionRange(shifted, editedRange)
        } else {
            accumulatedEdit = editedRange
        }
        if !editInProgress {
            // Undo/redo and other edits that bypassed shouldChangeText. textDidChange
            // normally follows; if it doesn't, finish the edit on the next turn.
            editInProgress = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.editInProgress else { return }
                self.afterEdit()
            }
        }
    }
}

enum Prefs {
    static let fontSize = "editorFontSize"
    static let typewriter = "typewriterScrolling"
    static let focusMode = "focusMode"
    static let elementLabels = "showElementLabels"
    static let pageBreaks = "showPageBreaks"
    static let claudeForSuggestions = "useClaudeForSuggestions"
    static let showWelcome = "showWelcomeOnStartup"
}
