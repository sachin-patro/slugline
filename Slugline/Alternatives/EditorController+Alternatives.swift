import AppKit
import SluglineKit

extension EditorController {
    /// The alternative under the caret/selection, or the one being edited.
    var alternativeAtCaret: UUID? {
        let sel = textView.selectedRange()
        return editingAlternative
            ?? alternatives.id(at: sel.location, in: storage)
            ?? alternatives.id(at: sel.location - 1, in: storage)
    }

    /// Selection (or the word at the caret) → a new alternative whose second version
    /// starts as a copy, selected, ready to be typed over.
    func newAlternative() {
        var sel = textView.selectedRange()
        if sel.length == 0 {
            // On an existing alternative, add another version to it.
            if let id = alternativeAtCaret {
                addVersion(to: id)
                return
            }
            sel = textView.selectionRange(forProposedRange: NSRange(location: sel.location, length: 0), granularity: .selectByWord)
        }
        sel = trimmedRange(sel)
        guard sel.length > 0 else { NSSound.beep(); return }

        // Exactly an existing alternative → add a version.
        let startID = alternatives.id(at: sel.location, in: storage)
        let endID = alternatives.id(at: sel.location + sel.length - 1, in: storage)
        if let startID, startID == endID, alternatives.range(of: startID, in: storage) == sel {
            addVersion(to: startID)
            return
        }
        // Overlapping alternatives would be ambiguous.
        var overlaps = false
        storage.enumerateAttribute(AlternativesStore.key, in: sel) { value, _, stop in
            if value != nil { overlaps = true; stop.pointee = true }
        }
        guard !overlaps else { NSSound.beep(); return }

        let original = text(in: sel)
        let id = alternatives.create(text: original)
        setAttribute(id, range: sel, undoable: true)
        editingAlternative = id
        textView.setSelectedRange(sel)
        updateCaretInfo()
        textView.needsDisplay = true
    }

    /// Create an alternative holding `variants`, with `active` live in the text at `range`.
    func makeAlternative(range: NSRange, variants: [String], active: Int) {
        let id = alternatives.create(text: variants[active], variants: variants, activeIndex: active)
        setAttribute(id, range: range, undoable: true)
        textView.needsDisplay = true
    }

    func addVersion(to id: UUID) {
        guard var entry = alternatives.entry(id), let r = alternatives.range(of: id, in: storage) else { return }
        let live = text(in: r)
        entry.variants[entry.activeIndex] = live
        entry.variants.append(live)
        let newIndex = entry.variants.count - 1
        entry.activeIndex = newIndex
        setEntryUndoably(entry, for: id)
        editingAlternative = id
        textView.setSelectedRange(r)
        textView.needsDisplay = true
    }

    func cycleAlternative(_ delta: Int, id explicitID: UUID? = nil) {
        guard let id = explicitID ?? alternativeAtCaret, let entry = alternatives.entry(id) else { NSSound.beep(); return }
        let count = entry.variants.count
        switchAlternative(id, to: ((entry.activeIndex + delta) % count + count) % count)
    }

    func switchAlternative(_ id: UUID, to index: Int) {
        guard var entry = alternatives.entry(id), entry.variants.indices.contains(index),
              let r = alternatives.range(of: id, in: storage) else { return }
        entry.variants[entry.activeIndex] = text(in: r)
        guard index != entry.activeIndex else { return }
        entry.activeIndex = index
        let newText = entry.variants[index]
        guard !newText.isEmpty else { NSSound.beep(); return }

        undoManager?.beginUndoGrouping()
        textView.breakUndoCoalescing()
        setEntryUndoably(entry, for: id)
        var attrs = storage.attributes(at: r.location, effectiveRange: nil)
        attrs[AlternativesStore.key] = id.uuidString
        let newRange = NSRange(location: r.location, length: (newText as NSString).length)
        editingAlternative = id
        replace(r, withAttributed: NSAttributedString(string: newText, attributes: attrs), select: newRange)
        undoManager?.endUndoGrouping()
        undoManager?.setActionName("Switch Alternative")
        textView.needsDisplay = true
    }

    /// Keep the live version; forget the others.
    func keepOnlyCurrent(_ id: UUID) {
        guard let r = alternatives.range(of: id, in: storage) else { return }
        undoManager?.beginUndoGrouping()
        setAttribute(nil, range: r, undoable: true, previous: id)
        setEntryUndoably(nil, for: id)
        undoManager?.endUndoGrouping()
        undoManager?.setActionName("Keep Alternative")
        if editingAlternative == id { editingAlternative = nil }
        textView.needsDisplay = true
    }

    func deleteCurrentVersion(_ id: UUID) {
        guard var entry = alternatives.entry(id) else { return }
        guard entry.variants.count > 2 else {
            // Deleting one of two: switch to the other and dissolve.
            let other = entry.activeIndex == 0 ? 1 : 0
            switchAlternative(id, to: other)
            keepOnlyCurrent(id)
            return
        }
        let doomed = entry.activeIndex
        let target = doomed == entry.variants.count - 1 ? doomed - 1 : doomed + 1
        switchAlternative(id, to: target)
        guard var updated = alternatives.entry(id) else { return }
        updated.variants.remove(at: doomed)
        updated.activeIndex = target > doomed ? target - 1 : target
        entry = updated
        setEntryUndoably(entry, for: id)
        textView.needsDisplay = true
    }

    // MARK: Menu

    func showAlternativeMenu(for id: UUID, at point: NSPoint, in view: NSView) {
        guard let entry = alternatives.entry(id), let r = alternatives.range(of: id, in: storage) else { return }
        alternatives.syncActive(id, liveText: text(in: r))
        let menu = NSMenu()
        let header = NSMenuItem(title: "Alternatives", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for (index, variant) in (alternatives.entry(id)?.variants ?? entry.variants).enumerated() {
            let flat = variant.replacingOccurrences(of: "\n", with: " ⏎ ")
            let title = flat.count > 70 ? String(flat.prefix(68)) + "…" : flat
            let item = NSMenuItem(title: title.isEmpty ? "(empty)" : title, action: #selector(menuSwitchAlternative(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = AlternativeMenuChoice(id: id, index: index)
            item.state = index == entry.activeIndex ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let add = NSMenuItem(title: "New Version", action: #selector(menuAddVersion(_:)), keyEquivalent: "")
        add.target = self
        add.representedObject = AlternativeMenuChoice(id: id, index: 0)
        menu.addItem(add)
        let delete = NSMenuItem(title: "Delete This Version", action: #selector(menuDeleteVersion(_:)), keyEquivalent: "")
        delete.target = self
        delete.representedObject = AlternativeMenuChoice(id: id, index: 0)
        menu.addItem(delete)
        let keep = NSMenuItem(title: "Keep This Version Only", action: #selector(menuKeepOnly(_:)), keyEquivalent: "")
        keep.target = self
        keep.representedObject = AlternativeMenuChoice(id: id, index: 0)
        menu.addItem(keep)
        menu.popUp(positioning: nil, at: point, in: view)
    }

    @objc func menuSwitchAlternative(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? AlternativeMenuChoice else { return }
        switchAlternative(choice.id, to: choice.index)
    }

    @objc func menuAddVersion(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? AlternativeMenuChoice else { return }
        addVersion(to: choice.id)
        focusTextView()
    }

    @objc func menuDeleteVersion(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? AlternativeMenuChoice else { return }
        deleteCurrentVersion(choice.id)
    }

    @objc func menuKeepOnly(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? AlternativeMenuChoice else { return }
        keepOnlyCurrent(choice.id)
    }

    @objc func menuNewAlternative(_ sender: Any?) {
        newAlternative()
    }

    @objc func menuAsk(_ sender: Any?) {
        assist.present(at: textView.selectedRange().location)
    }

    // MARK: Undo plumbing

    func setEntryUndoably(_ entry: AlternativesStore.Entry?, for id: UUID) {
        let previous = alternatives.entry(id)
        alternatives.setEntry(entry, for: id)
        publishContent()
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.setEntryUndoably(previous, for: id)
                target.textView.needsDisplay = true
            }
        }
    }

    private func setAttribute(_ id: UUID?, range: NSRange, undoable: Bool, previous: UUID? = nil) {
        storage.beginEditing()
        if let id {
            storage.addAttribute(AlternativesStore.key, value: id.uuidString, range: range)
        } else {
            storage.removeAttribute(AlternativesStore.key, range: range)
        }
        storage.endEditing()
        alternatives.touch()
        publishContent()
        guard undoable else { return }
        let prior = previous
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.setAttribute(prior, range: range, undoable: true, previous: id)
                target.textView.needsDisplay = true
            }
        }
    }

    private func trimmedRange(_ range: NSRange) -> NSRange {
        var r = range
        let s = storage.string as NSString
        while r.length > 0, let scalar = UnicodeScalar(s.character(at: r.location)), CharacterSet.whitespacesAndNewlines.contains(scalar) {
            r.location += 1
            r.length -= 1
        }
        while r.length > 0, let scalar = UnicodeScalar(s.character(at: r.location + r.length - 1)), CharacterSet.whitespacesAndNewlines.contains(scalar) {
            r.length -= 1
        }
        return r
    }
}

final class AlternativeMenuChoice: NSObject {
    let id: UUID
    let index: Int
    init(id: UUID, index: Int) {
        self.id = id
        self.index = index
    }
}
