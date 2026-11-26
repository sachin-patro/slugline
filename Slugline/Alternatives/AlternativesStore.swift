import AppKit
import Observation
import SluglineKit

/// "Alternative control": any span of the script — a word, a heading, a line, a paragraph —
/// can hold several versions. One is live in the text; the rest wait, never overwritten.
///
/// The span is tracked by a custom attribute on the text storage, so it moves and grows
/// naturally as the writer edits around and inside it.
@MainActor
@Observable
final class AlternativesStore {
    struct Entry: Equatable {
        var variants: [String]
        var activeIndex: Int
    }

    private(set) var entries: [UUID: Entry] = [:]
    /// Bumped on every change so views can redraw chips.
    private(set) var revision = 0

    static let key = ScreenplayStyler.alternativeKey

    // MARK: Lookup

    func id(at location: Int, in storage: NSTextStorage) -> UUID? {
        guard location >= 0, location < storage.length else { return nil }
        guard let value = storage.attribute(Self.key, at: location, effectiveRange: nil) as? String else { return nil }
        return UUID(uuidString: value)
    }

    /// Full extent of an alternative's live text.
    func range(of id: UUID, in storage: NSTextStorage) -> NSRange? {
        var found: NSRange?
        storage.enumerateAttribute(Self.key, in: NSRange(location: 0, length: storage.length)) { value, r, stop in
            guard let s = value as? String, s == id.uuidString else { return }
            if let f = found {
                found = NSUnionRange(f, r)
            } else {
                found = r
            }
        }
        return found
    }

    /// All live alternatives with their ranges, in document order.
    func liveRanges(in storage: NSTextStorage) -> [(id: UUID, range: NSRange)] {
        var result: [UUID: NSRange] = [:]
        storage.enumerateAttribute(Self.key, in: NSRange(location: 0, length: storage.length)) { value, r, _ in
            guard let s = value as? String, let id = UUID(uuidString: s), entries[id] != nil else { return }
            result[id] = result[id].map { NSUnionRange($0, r) } ?? r
        }
        return result.map { ($0.key, $0.value) }.sorted { $0.range.location < $1.range.location }
    }

    func entry(_ id: UUID) -> Entry? { entries[id] }

    // MARK: Mutation (model only — the controller performs the text edits)

    func create(text: String, variants: [String]? = nil, activeIndex: Int? = nil) -> UUID {
        let id = UUID()
        let v = variants ?? [text, text]
        entries[id] = Entry(variants: v, activeIndex: activeIndex ?? (v.count - 1))
        revision += 1
        return id
    }

    func setEntry(_ entry: Entry?, for id: UUID) {
        entries[id] = entry
        revision += 1
    }

    /// Records the live text as the active variant's current wording.
    func syncActive(_ id: UUID, liveText: String) {
        guard var e = entries[id], e.variants.indices.contains(e.activeIndex) else { return }
        if e.variants[e.activeIndex] != liveText {
            e.variants[e.activeIndex] = liveText
            entries[id] = e
        }
    }

    func touch() { revision += 1 }

    // MARK: Persistence

    func load(_ records: [AlternativeRecord], into storage: NSTextStorage) {
        entries = [:]
        for record in records {
            let r = NSRange(location: record.location, length: record.length)
            guard r.length > 0, r.location + r.length <= storage.length,
                  record.variants.indices.contains(record.activeIndex) else { continue }
            // Only reattach if the text still matches (the file may have been edited elsewhere).
            let live = (storage.string as NSString).substring(with: r)
            guard live == record.variants[record.activeIndex] else { continue }
            entries[record.id] = Entry(variants: record.variants, activeIndex: record.activeIndex)
            storage.addAttribute(Self.key, value: record.id.uuidString, range: r)
        }
        revision += 1
    }

    func records(from storage: NSTextStorage) -> [AlternativeRecord] {
        let ns = storage.string as NSString
        return liveRanges(in: storage).compactMap { item in
            guard var entry = entries[item.id] else { return nil }
            entry.variants[entry.activeIndex] = ns.substring(with: item.range)
            // A set with only one distinct wording left isn't worth keeping.
            guard Set(entry.variants).count > 1 || entry.variants.count > 1 else { return nil }
            return AlternativeRecord(id: item.id, location: item.range.location, length: item.range.length,
                                     variants: entry.variants, activeIndex: entry.activeIndex)
        }
    }
}
