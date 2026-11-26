import AppKit
import SluglineKit

/// Screenplay keystrokes: the "it just formats itself" part.
extension EditorController {
    private var ns: NSString { storage.string as NSString }

    private func line(_ i: Int) -> ScriptLine? {
        parsed.lines.indices.contains(i) ? parsed.lines[i] : nil
    }

    /// True when line `i` starts a new block (first line, or preceded by a blank line).
    func startsBlock(_ i: Int) -> Bool {
        guard i > 0, let prev = line(i - 1) else { return true }
        return prev.text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func isInDialogueBlock(_ i: Int) -> Bool {
        guard i > 0, let prev = line(i - 1), prev.range.length > 0 else { return false }
        return prev.type.isDialogueBlock
    }

    // MARK: Typing

    /// Returns true if the keystroke was handled here.
    func handleTyping(_ typed: String, replacementRange: NSRange) -> Bool {
        let sel = textView.selectedRange()
        guard replacementRange.location == NSNotFound || replacementRange == sel else { return false }

        if typed == "?" { assist.prewarm() }
        // "??" — ask for suggestions at the caret.
        if typed == "?", sel.length == 0, sel.location > 0, ns.character(at: sel.location - 1) == 0x3F {
            let at = sel.location - 1
            replace(NSRange(location: at, length: 1), with: "", select: NSRange(location: at, length: 0))
            assist.present(at: at)
            return true
        }

        guard let current = line(caretLine) else { return false }
        let lineText = current.text
        let trimmed = lineText.trimmingCharacters(in: .whitespaces)

        // "(" on an empty dialogue line opens a parenthetical: (|)
        if typed == "(", sel.length == 0, trimmed.isEmpty, caretElement == .dialogue {
            textView.superInsertText("()", replacementRange: sel)
            textView.setSelectedRange(NSRange(location: sel.location + 1, length: 0))
            return true
        }

        // Cues, headings and transitions are always capitals.
        if [.sceneHeading, .character, .transition].contains(caretElement), !trimmed.hasPrefix("@"), !trimmed.hasPrefix("!") {
            let upper = typed.uppercased()
            if upper != typed {
                textView.superInsertText(upper, replacementRange: sel)
                return true
            }
            return false
        }

        // "int." / "ext " at the start of a block becomes a scene heading, in capitals.
        if (typed == "." || typed == " "), sel.length == 0, startsBlock(caretLine),
           caretElement == .action || caretElement == .empty {
            let lineStart = current.range.location
            guard sel.location >= lineStart, sel.location <= lineStart + current.range.length else { return false }
            let before = ns.substring(with: NSRange(location: lineStart, length: sel.location - lineStart))
            let candidate = before + typed
            let t = candidate.trimmingCharacters(in: .whitespaces)
            if FountainParser.isSceneHeading(t + (typed == "." ? " " : "")), candidate != candidate.uppercased() {
                textView.superInsertText(candidate.uppercased(), replacementRange: NSRange(location: lineStart, length: sel.location - lineStart))
                return true
            }
        }
        return false
    }

    // MARK: Return

    func smartNewline(plain: Bool) {
        let sel = textView.selectedRange()
        guard let current = line(caretLine) else {
            textView.superInsertText("\n", replacementRange: sel)
            return
        }
        let trimmed = current.text.trimmingCharacters(in: .whitespaces)
        var insert = "\n"
        if !plain {
            switch caretElement {
            case .character, .parenthetical:
                // An empty "()" was a false start: drop it and continue as dialogue.
                if caretElement == .parenthetical, trimmed == "()" {
                    replace(current.range, with: "", select: NSRange(location: current.range.location, length: 0))
                    return
                }
                insert = "\n"
            case .dialogue:
                insert = trimmed.isEmpty ? "\n" : "\n\n"
            case .empty, .titlePage:
                insert = "\n"
            case .action where startsBlock(caretLine) && FountainParser.isCharacterCue(trimmed)
                && !FountainParser.isSceneHeading(trimmed) && !FountainParser.isTransition(trimmed):
                // A name in capitals on its own line + Return: that's a cue. Dialogue next.
                insert = "\n"
            default:
                insert = "\n\n"
            }
        }
        textView.breakUndoCoalescing()
        textView.superInsertText(insert, replacementRange: sel)
    }

    // MARK: Tab: cycle element

    static let cycle: [ElementType] = [.action, .character, .sceneHeading, .transition]

    func cycleElement(forward: Bool) {
        guard let current = line(caretLine) else { return }
        let type = caretElement
        let trimmed = current.text.trimmingCharacters(in: .whitespaces)

        // Inside a dialogue block: dialogue ⇄ parenthetical.
        if type == .dialogue || type == .parenthetical {
            setElement(type == .dialogue ? .parenthetical : .dialogue)
            return
        }

        let order = Self.cycle
        let index = order.firstIndex(of: type == .empty ? .action : type) ?? 0
        let next = order[(index + (forward ? 1 : order.count - 1)) % order.count]

        // A bare "INT. " placeholder counts as empty when cycling onward.
        if type == .sceneHeading, FountainParser.sceneHeadingPrefixes.contains(where: { trimmed.uppercased() == $0 || trimmed.uppercased() == $0 + "." }) {
            replace(current.range, with: "", select: NSRange(location: current.range.location, length: 0))
            setElement(next)
            return
        }
        setElement(next)
    }

    /// Turn the caret line into `target`, rewriting its Fountain markup as needed.
    func setElement(_ target: ElementType) {
        guard let current = line(caretLine) else { return }
        let i = caretLine
        let start = current.range.location
        let trimmed = current.text.trimmingCharacters(in: .whitespaces)
        let needsBlankBefore: Bool = [.sceneHeading, .character, .transition, .action, .centered, .section].contains(target)
            && !startsBlock(i)
        let prefix = needsBlankBefore ? "\n" : ""

        if trimmed.isEmpty {
            switch target {
            case .action:
                overrides[i] = nil
                if prefix.isEmpty { restyle(IndexSet(integer: i)); updateCaretInfo() } else { insertAtLine(current, prefix + "", caretOffset: 0) }
            case .character:
                if !prefix.isEmpty {
                    insertAtLine(current, prefix, caretOffset: 0)
                }
                overrides[caretLine] = .character
                restyle(IndexSet(integer: caretLine))
                updateCaretInfo()
            case .sceneHeading: insertAtLine(current, prefix + "INT. ", caretOffset: 0)
            case .transition: insertAtLine(current, prefix + "> ", caretOffset: 0)
            case .parenthetical where isInDialogueBlock(i): insertAtLine(current, "()", caretOffset: -1)
            case .dialogue: overrides[i] = nil; updateCaretInfo()
            case .centered: insertAtLine(current, prefix + "> ", caretOffset: 0, suffix: " <")
            case .section: insertAtLine(current, prefix + "# ", caretOffset: 0)
            case .synopsis: insertAtLine(current, "= ", caretOffset: 0)
            case .note: insertAtLine(current, "[[", caretOffset: 0, suffix: "]]")
            case .lyrics: insertAtLine(current, "~", caretOffset: 0)
            default: break
            }
            return
        }

        let core = coreText(of: current)
        let newText: String
        switch target {
        case .sceneHeading:
            let up = core.uppercased()
            newText = FountainParser.isSceneHeading(up) ? up : "." + up
        case .character:
            let up = core.uppercased()
            newText = FountainParser.isCharacterCue(up) ? up : "@" + core
        case .transition:
            let up = core.uppercased()
            newText = FountainParser.isTransition(up) ? up : "> " + up
        case .action:
            let looksSpecial = FountainParser.isSceneHeading(core) || FountainParser.isTransition(core)
                || (FountainParser.isCharacterCue(core) && i + 1 < parsed.lines.count && parsed.lines[i + 1].range.length > 0)
            newText = looksSpecial ? "!" + core : core
        case .parenthetical:
            newText = "(" + core.trimmingCharacters(in: CharacterSet(charactersIn: "()")) + ")"
        case .dialogue:
            newText = core.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        case .centered: newText = "> " + core + " <"
        case .lyrics: newText = "~" + core
        case .section: newText = "# " + core
        case .synopsis: newText = "= " + core
        case .note: newText = "[[" + core + "]]"
        default: return
        }
        let replacement = prefix + newText
        let caret = start + (replacement as NSString).length
        replace(current.range, with: replacement, select: NSRange(location: caret, length: 0))
    }

    private func insertAtLine(_ current: ScriptLine, _ text: String, caretOffset: Int, suffix: String = "") {
        let full = text + suffix
        let caret = current.range.location + (text as NSString).length + caretOffset
        replace(current.range, with: full, select: NSRange(location: caret, length: 0))
    }

    /// The line's text without its element markup (keeps inline emphasis and notes).
    private func coreText(of line: ScriptLine) -> String {
        var s = line.text.trimmingCharacters(in: .whitespaces)
        switch line.type {
        case .sceneHeading where s.hasPrefix("."): s.removeFirst()
        case .character where s.hasPrefix("@"): s.removeFirst()
        case .action where s.hasPrefix("!"): s.removeFirst()
        case .transition where s.hasPrefix(">"): s.removeFirst()
        case .centered:
            if s.hasPrefix(">") { s.removeFirst() }
            if s.hasSuffix("<") { s.removeLast() }
        case .section: s = String(s.drop(while: { $0 == "#" }))
        case .synopsis where s.hasPrefix("="): s.removeFirst()
        case .lyrics where s.hasPrefix("~"): s.removeFirst()
        case .note:
            if s.hasPrefix("[[") { s.removeFirst(2) }
            if s.hasSuffix("]]") { s.removeLast(2) }
        default: break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Emphasis

    func toggleEmphasis(_ marker: String) {
        let sel = textView.selectedRange()
        guard sel.length > 0 else {
            textView.superInsertText(marker + marker, replacementRange: sel)
            textView.setSelectedRange(NSRange(location: sel.location + (marker as NSString).length, length: 0))
            return
        }
        let m = (marker as NSString).length
        let selected = text(in: sel)
        if selected.hasPrefix(marker), selected.hasSuffix(marker), (selected as NSString).length >= 2 * m {
            let inner = (selected as NSString).substring(with: NSRange(location: m, length: (selected as NSString).length - 2 * m))
            replace(sel, with: inner, select: NSRange(location: sel.location, length: (inner as NSString).length))
            return
        }
        if sel.location >= m, sel.location + sel.length + m <= storage.length,
           text(in: NSRange(location: sel.location - m, length: m)) == marker,
           text(in: NSRange(location: sel.location + sel.length, length: m)) == marker {
            let outer = NSRange(location: sel.location - m, length: sel.length + 2 * m)
            replace(outer, with: selected, select: NSRange(location: outer.location, length: sel.length))
            return
        }
        replace(sel, with: marker + selected + marker, select: NSRange(location: sel.location + m, length: sel.length))
    }

    // MARK: Ghost completion

    static let extensions = ["V.O.)", "O.S.)", "O.C.)", "CONT'D)"]
    static let transitions = ["CUT TO:", "SMASH CUT TO:", "MATCH CUT TO:", "DISSOLVE TO:", "JUMP CUT TO:", "FADE TO BLACK.", "FADE OUT."]

    func computeGhost() -> ScreenplayTextView.Ghost? {
        let sel = textView.selectedRange()
        guard sel.length == 0, textView.window?.firstResponder === textView || textView.window == nil,
              let current = line(caretLine) else { return nil }
        let lineEnd = current.range.location + current.range.length
        guard sel.location == lineEnd, sel.location >= current.range.location else { return nil }
        let typed = current.text
        let trimmed = typed.trimmingCharacters(in: .whitespaces)

        switch caretElement {
        case .character:
            var name = trimmed.uppercased()
            if name.hasPrefix("@") { name.removeFirst() }
            guard !name.isEmpty else { return nil }
            if let open = name.lastIndex(of: "("), !name.contains(")") {
                let partial = String(name[name.index(after: open)...])
                if let ext = Self.extensions.first(where: { $0.hasPrefix(partial) && $0 != partial }) {
                    return .init(text: String(ext.dropFirst(partial.count)), acceptsOnReturn: true, replacementLine: nil)
                }
                return nil
            }
            if let match = parsed.characters.first(where: { $0.hasPrefix(name) && $0 != name }) {
                return .init(text: String(match.dropFirst(name.count)), acceptsOnReturn: true, replacementLine: nil)
            }
        case .sceneHeading:
            let up = trimmed.uppercased()
            if let dash = up.range(of: " - ", options: .backwards) {
                let partial = String(up[dash.upperBound...])
                guard !partial.isEmpty else { return nil }
                if let time = parsed.timesOfDay.first(where: { $0.hasPrefix(partial) && $0 != partial }) {
                    return .init(text: String(time.dropFirst(partial.count)), acceptsOnReturn: true, replacementLine: nil)
                }
                return nil
            }
            guard let prefix = FountainParser.sceneHeadingPrefixes.first(where: { up.hasPrefix($0) }) else { return nil }
            var rest = String(up.dropFirst(prefix.count))
            if rest.hasPrefix(".") { rest.removeFirst() }
            let partial = rest.trimmingCharacters(in: .whitespaces)
            guard !partial.isEmpty, rest.hasPrefix(" ") else { return nil }
            if let location = parsed.locations.first(where: { $0.hasPrefix(partial) && $0 != partial }) {
                return .init(text: String(location.dropFirst(partial.count)), acceptsOnReturn: true, replacementLine: nil)
            }
        case .transition:
            var up = trimmed.uppercased()
            if up.hasPrefix(">") { up = String(up.dropFirst()).trimmingCharacters(in: .whitespaces) }
            guard !up.isEmpty else { return nil }
            if let t = Self.transitions.first(where: { $0.hasPrefix(up) && $0 != up }) {
                return .init(text: String(t.dropFirst(up.count)), acceptsOnReturn: true, replacementLine: nil)
            }
        case .action, .empty:
            // Typing a known name at the start of a block: offer to make it a cue.
            guard startsBlock(caretLine), trimmed.count >= 2, !trimmed.contains(" "),
                  trimmed.allSatisfy({ $0.isLetter || $0 == "." || $0 == "'" || $0 == "-" }) else { return nil }
            let up = trimmed.uppercased()
            if let match = parsed.characters.first(where: { $0.hasPrefix(up) && $0 != up }) {
                let rest = String(match.dropFirst(up.count))
                // Show the remainder in the case being typed; accepting makes the whole line a cue.
                let shown = trimmed == up ? rest : rest.lowercased()
                return .init(text: shown, acceptsOnReturn: false, replacementLine: match)
            }
        default:
            break
        }
        return nil
    }

    func acceptGhost() {
        guard let ghost = textView.ghost, let current = line(caretLine) else { return }
        textView.ghost = nil
        if let replacement = ghost.replacementLine {
            let leading = current.text.prefix(while: { $0 == " " || $0 == "\t" })
            let newLine = String(leading) + replacement
            replace(current.range, with: newLine,
                    select: NSRange(location: current.range.location + (newLine as NSString).length, length: 0))
        } else {
            textView.superInsertText(ghost.text, replacementRange: textView.selectedRange())
        }
    }
}
