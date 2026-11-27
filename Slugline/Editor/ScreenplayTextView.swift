import AppKit
import SluglineKit

/// The writing surface. A TextKit 1 `NSTextView` that knows screenplay keystrokes:
/// Return and Tab move between elements, `??` asks for help, SmartType completes names.
final class ScreenplayTextView: NSTextView {
    weak var editor: EditorController?

    /// SmartType: options for what's being typed at the caret. The selected option is
    /// previewed inline as grey ghost text; a list appears when there's a choice to make.
    struct Completion: Equatable {
        enum Kind: Equatable { case headingPrefix, location, time, character, characterFromAction, cueExtension, transition }
        var kind: Kind
        var items: [String]
        var selected = 0
        /// What has been typed so far (it's replaced by the chosen item).
        var typed: String

        var current: String { items[selected] }

        /// The rest of the selected option, shown inline after the caret.
        var ghostText: String {
            let upperTyped = typed.uppercased()
            guard current.uppercased().hasPrefix(upperTyped) else { return "" }
            let rest = String(current.dropFirst(typed.count))
            // Echo the writer's case while they're typing a name in action (it becomes a cue on accept).
            return kind == .characterFromAction && typed != upperTyped ? rest.lowercased() : rest
        }

        var showsList: Bool { items.count > 1 || typed.isEmpty }

        /// Return accepts (cues, headings, transitions) — not a name typed in action.
        var acceptsOnReturn: Bool { kind != .characterFromAction }
    }

    var completion: Completion? {
        didSet { if completion != oldValue { needsDisplay = true } }
    }
    private var completionRowRects: [(Int, NSRect)] = []

    private(set) var chipRects: [(UUID, NSRect)] = []
    private var elementLabelRect: NSRect = .zero

    static let marginForLabels: CGFloat = 132

    // MARK: Layout

    override func setFrameSize(_ newSize: NSSize) {
        var size = newSize
        // Typewriter mode: room below the last line so it can sit mid-screen.
        if editor?.typewriterScrolling == true, let visible = enclosingScrollView?.contentSize.height,
           let lm = layoutManager, let tc = textContainer {
            let used = lm.usedRect(for: tc).height + textContainerInset.height * 2
            size.height = max(size.height, used + visible * 0.5)
        }
        super.setFrameSize(size)
        centerColumn()
    }

    func overscrollChanged() {
        sizeToFit()
        needsDisplay = true
    }

    func centerColumn() {
        guard let container = textContainer else { return }
        let column = container.size.width
        let inset = max(floor((bounds.width - column) / 2), Self.marginForLabels)
        if abs(textContainerInset.width - inset) > 0.5 {
            textContainerInset = NSSize(width: inset, height: 56)
        }
    }

    // MARK: Keys

    override func insertNewline(_ sender: Any?) {
        guard let editor else { return super.insertNewline(sender) }
        let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
        if let completion, completion.acceptsOnReturn, !shift {
            // "int" + Return becomes "INT. " and keeps going; otherwise accept and move on.
            if editor.acceptCompletion(chaining: completion.kind == .headingPrefix) { return }
        }
        editor.smartNewline(plain: shift)
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        // ⌥↩: always a plain line break.
        editor?.smartNewline(plain: true) ?? super.insertNewlineIgnoringFieldEditor(sender)
    }

    override func insertTab(_ sender: Any?) {
        guard let editor else { return super.insertTab(sender) }
        if completion != nil {
            _ = editor.acceptCompletion(chaining: true)
        } else {
            editor.cycleElement(forward: true)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        editor?.cycleElement(forward: false)
    }

    override func moveRight(_ sender: Any?) {
        if completion != nil, selectedRange().length == 0, let editor {
            _ = editor.acceptCompletion(chaining: false)
            return
        }
        super.moveRight(sender)
    }

    override func moveDown(_ sender: Any?) {
        if var c = completion, c.items.count > 1 {
            c.selected = (c.selected + 1) % c.items.count
            completion = c
            return
        }
        super.moveDown(sender)
    }

    override func moveUp(_ sender: Any?) {
        if var c = completion, c.items.count > 1 {
            c.selected = (c.selected + c.items.count - 1) % c.items.count
            completion = c
            return
        }
        super.moveUp(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        if completion != nil {
            completion = nil
            editor?.suppressGhostOnce()
            return
        }
        editor?.escapePressed()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard let editor, let typed = (string as? String) ?? (string as? NSAttributedString)?.string else {
            return super.insertText(string, replacementRange: replacementRange)
        }
        if editor.handleTyping(typed, replacementRange: replacementRange) { return }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// Lets the controller insert through the normal typing path (undo coalescing etc.).
    func superInsertText(_ string: String, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
    }

    // MARK: Geometry helpers

    /// Rect (view coordinates) of the insertion point at `location`.
    func caretRect(at location: Int) -> NSRect {
        guard let window else { return .zero }
        var actual = NSRange()
        let screen = firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: &actual)
        let inWindow = window.convertFromScreen(screen)
        return convert(inWindow, from: nil)
    }

    /// The line-fragment rect (view coordinates) holding the character at `location`.
    func lineRect(atCharacter location: Int) -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer else { return nil }
        let length = textStorage?.length ?? 0
        var rect: NSRect
        if location >= length {
            if lm.extraLineFragmentTextContainer != nil {
                rect = lm.extraLineFragmentRect
            } else if length > 0 {
                rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: length - 1), effectiveRange: nil)
            } else {
                return nil
            }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: location)
            rect = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        _ = tc
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    func rects(forCharacterRange range: NSRange) -> [NSRect] {
        guard let lm = layoutManager, let tc = textContainer, range.length > 0 else { return [] }
        let glyphs = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var result: [NSRect] = []
        lm.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: tc) { r, _ in
            result.append(r.offsetBy(dx: self.textContainerOrigin.x, dy: self.textContainerOrigin.y))
        }
        return result
    }

    // MARK: Drawing

    /// Margin adornments (chips, element label, page breaks, ghost text) are drawn in a
    /// transparent overlay above the text: NSTextView clips its own drawing to the text.
    private lazy var overlay: AdornmentOverlay = {
        let view = AdornmentOverlay(frame: bounds)
        view.autoresizingMask = [.width, .height]
        view.textView = self
        addSubview(view)
        return view
    }()

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            super.needsDisplay = newValue
            if newValue { overlay.needsDisplay = true }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        _ = overlay
    }

    fileprivate func drawAdornments(in dirtyRect: NSRect) {
        guard let editor else { return }
        drawPageBreaks(editor: editor, dirtyRect: dirtyRect)
        drawAlternatives(editor: editor, dirtyRect: dirtyRect)
        drawElementLabel(editor: editor)
        drawCompletion(editor: editor)
    }

    private func drawCompletion(editor: EditorController) {
        completionRowRects = []
        guard let completion, selectedRange().length == 0 else { return }
        let location = selectedRange().location
        let caret = caretRect(at: location)
        guard caret != .zero, let line = lineRect(atCharacter: location) else { return }
        var attrs = typingAttributes
        attrs.removeValue(forKey: .paragraphStyle)
        attrs.removeValue(forKey: ScreenplayStyler.alternativeKey)
        let font = (attrs[.font] as? NSFont) ?? Typography.font(size: editor.metrics.fontSize)

        // Inline preview of the selected option. Glyphs sit at the top of their line fragment.
        let ghostText = completion.ghostText
        if !ghostText.isEmpty {
            var ghostAttrs = attrs
            ghostAttrs[.foregroundColor] = Typography.ghost
            (ghostText as NSString).draw(at: NSPoint(x: caret.minX, y: line.minY), withAttributes: ghostAttrs)
        }
        guard completion.showsList else { return }

        // The list, aligned under the start of what's being typed.
        let rowFont = Typography.font(size: max(editor.metrics.fontSize - 2, 11))
        let rowHeight = ceil(rowFont.boundingRectForFont.height) + 8
        let maxRows = 7
        let visibleCount = min(completion.items.count, maxRows)
        let first = min(max(0, completion.selected - maxRows + 1), max(0, completion.items.count - maxRows))
        let rowAttrs: [NSAttributedString.Key: Any] = [.font: rowFont, .foregroundColor: NSColor.labelColor]
        let widest = completion.items.map { ($0 as NSString).size(withAttributes: rowAttrs).width }.max() ?? 100
        let hintAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.tertiaryLabelColor]
        let hint = "⇥ choose   ↑↓ move   esc" as NSString
        let width = max(widest + 28, hint.size(withAttributes: hintAttrs).width + 24, 150)
        let height = CGFloat(visibleCount) * rowHeight + 26
        let typedWidth = (completion.typed as NSString).size(withAttributes: [.font: font]).width
        var origin = NSPoint(x: caret.minX - typedWidth - 10, y: line.minY + font.boundingRectForFont.height + 6)
        if origin.y + height > visibleRect.maxY - 8 { origin.y = line.minY - height - 6 }
        let panel = NSRect(origin: origin, size: NSSize(width: width, height: height))

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.set()
        let background = NSBezierPath(roundedRect: panel, xRadius: 9, yRadius: 9)
        NSColor.controlBackgroundColor.setFill()
        background.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        background.lineWidth = 0.5
        background.stroke()

        for (offset, index) in (first..<(first + visibleCount)).enumerated() {
            let row = NSRect(x: panel.minX + 4, y: panel.minY + 4 + CGFloat(offset) * rowHeight, width: panel.width - 8, height: rowHeight)
            if index == completion.selected {
                Typography.alternativeTint.withAlphaComponent(0.18).setFill()
                NSBezierPath(roundedRect: row, xRadius: 5, yRadius: 5).fill()
            }
            let text = completion.items[index] as NSString
            text.draw(at: NSPoint(x: row.minX + 10, y: row.minY + 4), withAttributes: rowAttrs)
            completionRowRects.append((index, row))
        }
        hint.draw(at: NSPoint(x: panel.minX + 14, y: panel.maxY - 19), withAttributes: hintAttrs)
    }

    private func drawElementLabel(editor: EditorController) {
        elementLabelRect = .zero
        guard editor.showsElementLabels, window?.firstResponder === self else { return }
        guard let lineStart = editor.caretLineStart, let rect = lineRect(atCharacter: lineStart) else { return }
        let label = editor.caretElement.labelText
        guard !label.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.tertiaryLabelColor,
            .kern: 0.8,
        ]
        let text = label.uppercased() as NSString
        let size = text.size(withAttributes: attrs)
        let x = textContainerOrigin.x - 28 - size.width
        let fontHeight = (typingAttributes[.font] as? NSFont)?.boundingRectForFont.height ?? 16
        let y = rect.minY + (min(rect.height, fontHeight) - size.height) / 2 + 1
        text.draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
        elementLabelRect = NSRect(x: x - 6, y: y - 3, width: size.width + 12, height: size.height + 6)
    }

    private func drawPageBreaks(editor: EditorController, dirtyRect: NSRect) {
        guard editor.showsPageBreaks else { return }
        let column = textContainer?.size.width ?? 0
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]
        for (page, location) in editor.pageStarts {
            guard let rect = lineRect(atCharacter: location) else { continue }
            let y = rect.minY - 2
            guard y > dirtyRect.minY - 20, y < dirtyRect.maxY + 20 else { continue }
            let path = NSBezierPath()
            path.move(to: NSPoint(x: textContainerOrigin.x - 12, y: y))
            path.line(to: NSPoint(x: textContainerOrigin.x + column + 12, y: y))
            path.lineWidth = 0.5
            path.setLineDash([2, 3], count: 2, phase: 0)
            NSColor.separatorColor.setStroke()
            path.stroke()
            let label = "\(page)." as NSString
            label.draw(at: NSPoint(x: textContainerOrigin.x + column + 20, y: y - 6), withAttributes: attrs)
        }
    }

    private func drawAlternatives(editor: EditorController, dirtyRect: NSRect) {
        guard let storage = textStorage else { return }
        chipRects = []
        let column = textContainer?.size.width ?? 0
        for (id, range) in editor.alternatives.liveRanges(in: storage) {
            guard let entry = editor.alternatives.entry(id) else { continue }
            let rects = rects(forCharacterRange: range)
            guard let first = rects.first else { continue }
            let isActive = editor.editingAlternative == id
            let tint = Typography.alternativeTint.withAlphaComponent(isActive ? 0.9 : 0.55)
            // Dotted underline under every line of the span.
            for r in rects where r.intersects(dirtyRect.insetBy(dx: 0, dy: -40)) {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: r.minX, y: r.maxY - (editor.metrics.lineSpacing) + 1))
                path.line(to: NSPoint(x: r.maxX, y: r.maxY - (editor.metrics.lineSpacing) + 1))
                path.lineWidth = isActive ? 1.5 : 1
                path.setLineDash([1, 2.5], count: 2, phase: 0)
                path.lineCapStyle = .round
                tint.setStroke()
                path.stroke()
            }
            if isActive {
                Typography.alternativeTint.withAlphaComponent(0.07).setFill()
                for r in rects { NSBezierPath(roundedRect: r.insetBy(dx: -2, dy: 0), xRadius: 3, yRadius: 3).fill() }
            }
            // Chip in the right margin: "2 / 3".
            let label = "\(entry.activeIndex + 1)/\(entry.variants.count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: Typography.alternativeTint,
            ]
            let size = label.size(withAttributes: attrs)
            let chip = NSRect(x: textContainerOrigin.x + column + 18, y: first.minY + 1, width: size.width + 14, height: size.height + 4)
            let pill = NSBezierPath(roundedRect: chip, xRadius: chip.height / 2, yRadius: chip.height / 2)
            Typography.alternativeTint.withAlphaComponent(isActive ? 0.18 : 0.1).setFill()
            pill.fill()
            label.draw(at: NSPoint(x: chip.minX + 7, y: chip.minY + 2), withAttributes: attrs)
            chipRects.append((id, chip))
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let (index, _) = completionRowRects.first(where: { $0.1.contains(point) }), var c = completion {
            c.selected = index
            completion = c
            _ = editor?.acceptCompletion(chaining: true)
            return
        }
        if let (id, rect) = chipRects.first(where: { $0.1.insetBy(dx: -4, dy: -4).contains(point) }) {
            editor?.showAlternativeMenu(for: id, at: NSPoint(x: rect.minX, y: rect.maxY), in: self)
            return
        }
        if elementLabelRect.contains(point) {
            editor?.showElementGuide(relativeTo: elementLabelRect, of: self)
            return
        }
        super.mouseDown(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for (_, rect) in chipRects { addCursorRect(rect, cursor: .pointingHand) }
        if elementLabelRect != .zero { addCursorRect(elementLabelRect, cursor: .pointingHand) }
    }

    // MARK: Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard let editor else { return menu }
        menu.insertItem(.separator(), at: 0)
        let ask = NSMenuItem(title: "Suggestions…  (??)", action: #selector(EditorController.menuAsk(_:)), keyEquivalent: "")
        ask.target = editor
        menu.insertItem(ask, at: 0)
        let alt = NSMenuItem(title: "New Alternative", action: #selector(EditorController.menuNewAlternative(_:)), keyEquivalent: "")
        alt.target = editor
        menu.insertItem(alt, at: 0)
        return menu
    }
}

extension ElementType {
    /// Label shown in the margin beside the caret.
    var labelText: String {
        switch self {
        case .empty: "Action"
        case .boneyard: "Omitted"
        default: displayName
        }
    }
}

/// Transparent, click-through layer for the text view's margin drawing.
final class AdornmentOverlay: NSView {
    weak var textView: ScreenplayTextView?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        textView?.drawAdornments(in: dirtyRect)
    }
}
