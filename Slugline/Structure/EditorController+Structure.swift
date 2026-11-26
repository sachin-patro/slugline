import AppKit
import PDFKit
import SluglineKit
import UniformTypeIdentifiers

extension EditorController {
    // MARK: Navigation

    func jump(toLine line: Int, select: Bool = false) {
        guard parsed.lines.indices.contains(line) else { return }
        let r = parsed.lines[line].range
        mode = .write
        textView.setSelectedRange(select ? r : NSRange(location: r.location, length: 0))
        centerCaret()
        focusTextView()
    }

    func jump(to scene: ScriptScene) {
        jump(toLine: scene.lineIndex)
    }

    func centerCaret() {
        guard let rect = textView.lineRect(atCharacter: textView.selectedRange().location) else { return }
        let clip = scrollView.contentView
        let y = max(min(rect.midY - clip.bounds.height * 0.35, textView.frame.height - clip.bounds.height), 0)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
        }
        scrollView.reflectScrolledClipView(clip)
    }

    /// Find and select an exact snippet of the script (used by coach notes).
    @discardableResult
    func reveal(quote: String) -> Bool {
        let q = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        let ns = storage.string as NSString
        var r = ns.range(of: q, options: [.caseInsensitive])
        if r.location == NSNotFound, q.count > 24 {
            r = ns.range(of: String(q.prefix(24)), options: [.caseInsensitive])
        }
        guard r.location != NSNotFound else { return false }
        mode = .write
        textView.setSelectedRange(r)
        centerCaret()
        textView.showFindIndicator(for: r)
        focusTextView()
        return true
    }

    // MARK: Reordering scenes

    /// Move scene `from` so it sits before the scene currently at `to` (or at the end).
    func moveScene(from: Int, to: Int) {
        let scenes = parsed.scenes
        guard scenes.indices.contains(from), to >= 0, to <= scenes.count, to != from, to != from + 1 else { return }
        let ns = storage.string as NSString

        func segment(_ i: Int) -> NSRange { scenes[i].range }
        let moving = segment(from)
        var movingText = storage.attributedSubstring(from: moving).mutableCopy() as! NSMutableAttributedString
        // Every scene ends with a blank line so it reads cleanly wherever it lands.
        if !movingText.string.hasSuffix("\n\n") {
            let add = movingText.string.hasSuffix("\n") ? "\n" : "\n\n"
            movingText.append(NSAttributedString(string: add))
        }

        let insertAt: Int = to < scenes.count ? segment(to).location : {
            let last = segment(scenes.count - 1)
            return last.location + last.length
        }()

        // Build the replacement for the span covering both positions.
        let spanStart = min(moving.location, insertAt)
        let spanEnd = max(moving.location + moving.length, insertAt)
        let span = NSRange(location: spanStart, length: spanEnd - spanStart)
        let result = NSMutableAttributedString()
        if insertAt < moving.location {
            result.append(movingText)
            result.append(storage.attributedSubstring(from: NSRange(location: insertAt, length: moving.location - insertAt)))
        } else {
            let between = NSRange(location: moving.location + moving.length, length: insertAt - (moving.location + moving.length))
            let middle = storage.attributedSubstring(from: between).mutableCopy() as! NSMutableAttributedString
            if !middle.string.hasSuffix("\n\n"), insertAt == ns.length {
                middle.append(NSAttributedString(string: middle.string.hasSuffix("\n") ? "\n" : "\n\n"))
            }
            result.append(middle)
            result.append(movingText)
        }
        // Don't leave a trailing pile of blank lines at the very end.
        if spanEnd == ns.length {
            while result.string.hasSuffix("\n\n\n") { result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1)) }
        }
        movingText = NSMutableAttributedString()

        undoManager?.beginUndoGrouping()
        textView.breakUndoCoalescing()
        replace(span, withAttributed: result, select: nil)
        undoManager?.endUndoGrouping()
        undoManager?.setActionName("Move Scene")
        restyleAll()
    }

    /// Set (or clear) the `= synopsis` line directly under a scene heading.
    func setSynopsis(_ text: String, for scene: ScriptScene) {
        let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let headingLine = parsed.lines[scene.lineIndex]
        let next = scene.lineIndex + 1
        if parsed.lines.indices.contains(next), parsed.lines[next].type == .synopsis {
            let r = parsed.lines[next].range
            if clean.isEmpty {
                replace(NSRange(location: r.location - 1, length: r.length + 1), with: "")
            } else {
                replace(r, with: "= " + clean)
            }
        } else if !clean.isEmpty {
            let end = headingLine.range.location + headingLine.range.length
            replace(NSRange(location: end, length: 0), with: "\n= " + clean)
        }
    }

    // MARK: Export

    func exportPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedFilename + ".pdf"
        panel.beginSheetModal(for: textView.window ?? NSApp.keyWindow ?? NSWindow()) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            let data = PDFRenderer.render(Paginator.paginate(self.parsed))
            do { try data.write(to: url) } catch { self.present(error) }
        }
    }

    func exportFinalDraft() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "fdx") ?? .xml]
        panel.nameFieldStringValue = suggestedFilename + ".fdx"
        panel.beginSheetModal(for: textView.window ?? NSApp.keyWindow ?? NSWindow()) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do { try Data(FinalDraft.export(self.parsed).utf8).write(to: url) } catch { self.present(error) }
        }
    }

    func printScript() {
        let data = PDFRenderer.render(Paginator.paginate(parsed))
        guard let pdf = PDFDocument(data: data) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        guard let op = pdf.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        if let window = textView.window {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    var suggestedFilename: String {
        let base = parsed.title.map { InlineMarkup.printable($0).string } ?? windowTitle ?? "Screenplay"
        return base.replacingOccurrences(of: "/", with: "-")
    }

    var windowTitle: String? {
        textView.window?.representedURL?.deletingPathExtension().lastPathComponent
    }

    func present(_ error: Error) {
        let alert = NSAlert(error: error)
        if let window = textView.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
