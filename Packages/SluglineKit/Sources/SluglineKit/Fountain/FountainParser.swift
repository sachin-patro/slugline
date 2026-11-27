import Foundation

/// One physical line of the script, classified.
///
/// Ranges are UTF-16 offsets (`NSString` semantics) so they map directly onto
/// `NSTextStorage` in the editor.
public struct ScriptLine: Sendable, Equatable {
    public var type: ElementType
    /// The line's range in the document, excluding its newline.
    public var range: NSRange
    /// The raw text of the line, exactly as typed.
    public var text: String
    /// Length (UTF-16) of leading markup the reader shouldn't see: forcing characters
    /// like `@ ! . > ~ =` or `#` runs, plus leading whitespace before them.
    public var leadingMarkerLength: Int = 0
    /// Range (relative to the line start) of trailing markup: `<` for centered text,
    /// `^` for dual dialogue, `#12#` scene numbers.
    public var trailingMarkerRange: NSRange?
    public var sceneNumber: String?
    public var isDualDialogue: Bool = false
    /// Number of `#` for sections (1 = act, 2 = sequence, …).
    public var sectionDepth: Int = 0

    /// The line's text with forcing markup removed — what reads on the page.
    public var displayText: String {
        let ns = text as NSString
        var start = min(leadingMarkerLength, ns.length)
        var end = ns.length
        if let trailing = trailingMarkerRange, trailing.location >= start {
            end = min(end, trailing.location)
        }
        if start > end { start = end }
        return ns.substring(with: NSRange(location: start, length: end - start))
            .trimmingCharacters(in: .whitespaces)
    }
}

public struct TitlePageField: Sendable, Equatable {
    public var key: String
    public var value: String
}

/// A scene: a heading plus everything up to the next heading or section.
public struct ScriptScene: Sendable, Equatable, Identifiable {
    /// Stable within one parse: the heading's line index.
    public var id: Int { lineIndex }
    public var index: Int
    public var lineIndex: Int
    public var heading: String
    public var sceneNumber: String?
    /// From the heading line start to the start of the next scene/section (or document end).
    public var range: NSRange
    public var synopses: [String]
    /// A short taste of the scene: its first action line.
    public var preview: String
    /// Character cues that speak in this scene, in order of first appearance.
    public var characters: [String]
    /// Lines (inclusive) covered by this scene.
    public var lineRange: ClosedRange<Int>
}

public struct ScriptSection: Sendable, Equatable, Identifiable {
    public var id: Int { lineIndex }
    public var lineIndex: Int
    public var title: String
    public var depth: Int
}

/// The result of parsing a Fountain document.
public struct ParsedScript: Sendable {
    public var lines: [ScriptLine]
    public var titlePage: [TitlePageField]
    public var scenes: [ScriptScene]
    public var sections: [ScriptSection]
    /// Character names (without extensions), most frequent speaker first.
    public var characters: [String]
    /// Scene locations (e.g. `KITCHEN`), most used first.
    public var locations: [String]
    /// Times of day used in headings plus common defaults.
    public var timesOfDay: [String]

    public static let empty = ParsedScript(lines: [], titlePage: [], scenes: [], sections: [], characters: [], locations: [], timesOfDay: [])

    /// Index of the line containing the UTF-16 offset `location`.
    public func lineIndex(containing location: Int) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let r = lines[mid].range
            if location < r.location {
                high = mid - 1
            } else if location > r.location + r.length {
                low = mid + 1
            } else {
                return mid
            }
        }
        return min(max(low, 0), lines.count - 1)
    }

    /// The scene containing a line, if any.
    public func scene(containingLine line: Int) -> ScriptScene? {
        scenes.last { $0.lineIndex <= line && $0.lineRange.contains(line) }
    }

    /// Title from the title page, if present.
    public var title: String? {
        titlePage.first { $0.key.lowercased() == "title" }?.value
    }
}

public enum FountainParser {
    /// Parse Fountain text.
    ///
    /// - Parameter cursorLine: The line the writer's caret is on. Used to resolve the
    ///   ambiguity of a character cue that has no dialogue *yet* — while you're typing it,
    ///   an all-caps line is shown as a character, not shouted action.
    public static func parse(_ text: String, cursorLine: Int? = nil) -> ParsedScript {
        let ns = text as NSString
        let ranges = lineRanges(in: ns)
        let raw = ranges.map { ns.substring(with: $0) }
        let trimmed = raw.map { $0.trimmingCharacters(in: .whitespaces) }
        let n = raw.count

        var lines = (0..<n).map { ScriptLine(type: .action, range: ranges[$0], text: raw[$0]) }
        var titlePage: [TitlePageField] = []

        // Title page: only if the very first line is `Key: value`.
        var start = 0
        if n > 0, titleKey(in: raw[0]) != nil {
            var i = 0
            while i < n, !trimmed[i].isEmpty {
                lines[i].type = .titlePage
                if let (key, value) = titleKey(in: raw[i]), !raw[i].hasPrefix(" "), !raw[i].hasPrefix("\t") {
                    titlePage.append(TitlePageField(key: key, value: value))
                } else if !titlePage.isEmpty {
                    let extra = trimmed[i]
                    let existing = titlePage[titlePage.count - 1].value
                    titlePage[titlePage.count - 1].value = existing.isEmpty ? extra : existing + "\n" + extra
                }
                i += 1
            }
            start = i
        }

        var inBoneyard = false
        var inNote = false
        var inDialogue = false

        func previousIsBreak(_ idx: Int) -> Bool {
            if idx == start { return true }
            let prev = lines[idx - 1].type
            switch prev {
            case .empty, .pageBreak, .section, .synopsis, .boneyard, .titlePage: return true
            case .note: return previousIsBreak(idx - 1)
            default: return false
            }
        }

        var idx = start
        while idx < n {
            defer { idx += 1 }
            let line = raw[idx]
            let t = trimmed[idx]
            let leadingWS = (line as NSString).length - (line.drop(while: { $0 == " " || $0 == "\t" }) as Substring).utf16.count

            if inBoneyard {
                lines[idx].type = .boneyard
                if line.contains("*/") { inBoneyard = false }
                continue
            }
            if t.hasPrefix("/*") {
                lines[idx].type = .boneyard
                let afterOpen = t.dropFirst(2)
                inBoneyard = !afterOpen.contains("*/")
                inDialogue = false
                continue
            }
            if inNote {
                lines[idx].type = .note
                if line.contains("]]") { inNote = false }
                continue
            }
            if t.hasPrefix("[[") {
                if t.hasSuffix("]]") && t.count >= 4 {
                    lines[idx].type = .note
                    continue
                }
                if !t.contains("]]") {
                    lines[idx].type = .note
                    inNote = true
                    continue
                }
            }

            if t.isEmpty {
                // Two spaces inside dialogue = an intentional blank line in the speech.
                if inDialogue, line.count >= 2 {
                    lines[idx].type = .dialogue
                } else if inDialogue, cursorLine == idx,
                          lines[idx - 1].type.isDialogueBlock {
                    // Caret waiting under a cue: that's where the dialogue goes.
                    lines[idx].type = .dialogue
                } else {
                    lines[idx].type = .empty
                    inDialogue = false
                }
                continue
            }

            if inDialogue {
                if t.hasPrefix("(") {
                    lines[idx].type = .parenthetical
                } else if t.hasPrefix("~") {
                    lines[idx].type = .lyrics
                    lines[idx].leadingMarkerLength = leadingWS + 1
                } else {
                    lines[idx].type = .dialogue
                }
                continue
            }

            let prevBreak = previousIsBreak(idx)

            // Page break: === (three or more)
            if t.hasPrefix("==="), t.allSatisfy({ $0 == "=" }) {
                lines[idx].type = .pageBreak
                continue
            }
            // Section: # Act One
            if t.hasPrefix("#") {
                let depth = t.prefix(while: { $0 == "#" }).count
                lines[idx].type = .section
                lines[idx].sectionDepth = depth
                lines[idx].leadingMarkerLength = leadingWS + depth
                continue
            }
            // Synopsis: = what happens
            if t.hasPrefix("=") {
                lines[idx].type = .synopsis
                lines[idx].leadingMarkerLength = leadingWS + 1
                continue
            }
            // Lyrics: ~ la la la
            if t.hasPrefix("~") {
                lines[idx].type = .lyrics
                lines[idx].leadingMarkerLength = leadingWS + 1
                continue
            }
            // Forced action: !
            if t.hasPrefix("!") {
                lines[idx].type = .action
                lines[idx].leadingMarkerLength = leadingWS + 1
                continue
            }
            // Centered: > THE END <
            if t.hasPrefix(">"), t.hasSuffix("<"), t.count >= 2 {
                lines[idx].type = .centered
                lines[idx].leadingMarkerLength = leadingWS + 1
                let lineLen = (line as NSString).length
                let trailingWS = lineLen - leadingWS - (t as NSString).length
                lines[idx].trailingMarkerRange = NSRange(location: lineLen - trailingWS - 1, length: 1 + trailingWS)
                continue
            }
            // Forced transition: > CUT TO BLACK
            if t.hasPrefix(">") {
                lines[idx].type = .transition
                lines[idx].leadingMarkerLength = leadingWS + 1
                continue
            }
            // Forced scene heading: .FLASHBACK
            if t.hasPrefix("."), !t.hasPrefix(".."), t.count > 1 {
                lines[idx].type = .sceneHeading
                lines[idx].leadingMarkerLength = leadingWS + 1
                applySceneNumber(&lines[idx])
                continue
            }
            // Forced character: @McCLANE
            if t.hasPrefix("@") {
                lines[idx].type = .character
                lines[idx].leadingMarkerLength = leadingWS + 1
                applyDualMarker(&lines[idx])
                inDialogue = true
                continue
            }

            if prevBreak, isSceneHeading(t) {
                lines[idx].type = .sceneHeading
                lines[idx].leadingMarkerLength = leadingWS
                applySceneNumber(&lines[idx])
                continue
            }
            if prevBreak, isTransition(t) {
                let nextBlank = idx + 1 >= n || trimmed[idx + 1].isEmpty
                if nextBlank {
                    lines[idx].type = .transition
                    lines[idx].leadingMarkerLength = leadingWS
                    continue
                }
            }
            if prevBreak, isCharacterCue(t) {
                let nextHasText = idx + 1 < n && !trimmed[idx + 1].isEmpty
                // The caret waiting on the empty line under a cue: dialogue is coming.
                let typingIt = cursorLine == idx + 1 && idx + 1 < n && trimmed[idx + 1].isEmpty
                if nextHasText || typingIt {
                    lines[idx].type = .character
                    lines[idx].leadingMarkerLength = leadingWS
                    applyDualMarker(&lines[idx])
                    inDialogue = true
                    continue
                }
            }

            lines[idx].type = .action
        }

        return assemble(lines: lines, titlePage: titlePage, ns: ns)
    }

    // MARK: - Classification helpers

    public static let sceneHeadingPrefixes = ["INT./EXT", "INT/EXT", "EXT./INT", "EXT/INT", "I/E", "E/I", "INT", "EXT", "EST"]

    /// True if `s` has a lowercase letter before any "(" — the cheap way to rule out
    /// all-caps elements (cues, transitions) for ordinary prose lines.
    @inline(__always)
    static func hasLowercaseBeforeParen(_ s: String) -> Bool {
        for scalar in s.unicodeScalars {
            if scalar == "(" { return false }
            if scalar.properties.isLowercase { return true }
        }
        return false
    }

    public static func isSceneHeading(_ trimmed: String) -> Bool {
        // Only the first few characters matter.
        guard let first = trimmed.unicodeScalars.first, "IiEe".unicodeScalars.contains(first) else { return false }
        let upper = String(trimmed.prefix(10)).uppercased()
        for prefix in sceneHeadingPrefixes where upper.hasPrefix(prefix) {
            let rest = upper.dropFirst(prefix.count)
            guard let next = rest.first else { return false }
            return next == "." || next == " "
        }
        return false
    }

    static let standaloneTransitions: Set<String> = ["FADE OUT.", "FADE TO BLACK.", "CUT TO BLACK.", "FADE OUT", "THE END."]

    public static func isTransition(_ trimmed: String) -> Bool {
        guard !hasLowercaseBeforeParen(trimmed), !trimmed.contains("("), trimmed.contains(where: \.isLetter) else { return false }
        return trimmed.hasSuffix("TO:") || standaloneTransitions.contains(trimmed)
    }

    /// An all-caps line (ignoring a trailing `(V.O.)`-style extension) that could be a cue.
    public static func isCharacterCue(_ trimmed: String) -> Bool {
        guard !hasLowercaseBeforeParen(trimmed) || trimmed.hasPrefix("@") else { return false }
        // Nothing may follow an extension: "MAYA (30s) enters." is action.
        var body = trimmed
        if body.hasSuffix("^") { body.removeLast() }
        body = body.trimmingCharacters(in: .whitespaces)
        if let open = body.firstIndex(of: "(") {
            guard body.hasSuffix(")"), body[open...].filter({ $0 == ")" }).count == 1 else { return false }
        }
        let name = characterName(from: trimmed)
        guard !name.isEmpty, name.count <= 50, name.contains(where: \.isLetter) else { return false }
        guard !name.hasSuffix(":") else { return false }
        return name == name.uppercased()
    }

    /// `BOB (V.O.) ^` → `BOB`. `@McCLANE` → `McCLANE`.
    public static func characterName(from cue: String) -> String {
        var s = cue.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("@") { s.removeFirst() }
        if s.hasSuffix("^") { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        if let paren = s.firstIndex(of: "(") {
            s = String(s[..<paren])
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func titleKey(in line: String) -> (String, String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, key.count <= 30,
              key.allSatisfy({ $0.isLetter || $0 == " " || $0 == "_" || $0 == "-" }) else { return nil }
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    static func applySceneNumber(_ line: inout ScriptLine) {
        // INT. HOUSE - DAY #1A#
        let ns = line.text as NSString
        let trimmedEnd = line.text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        guard trimmedEnd.hasSuffix("#") else { return }
        let body = trimmedEnd.dropLast()
        guard let open = body.lastIndex(of: "#") else { return }
        let number = String(body[body.index(after: open)...])
        guard !number.isEmpty, !number.contains(" ") else { return }
        let openOffset = trimmedEnd.utf16.distance(from: trimmedEnd.startIndex, to: open)
        // Include whitespace before the opening #.
        var markerStart = openOffset
        while markerStart > 0, ns.character(at: markerStart - 1) == 0x20 { markerStart -= 1 }
        guard markerStart >= line.leadingMarkerLength else { return }
        line.sceneNumber = number
        line.trailingMarkerRange = NSRange(location: markerStart, length: ns.length - markerStart)
    }

    static func applyDualMarker(_ line: inout ScriptLine) {
        let ns = line.text as NSString
        let trimmedEnd = line.text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        guard trimmedEnd.hasSuffix("^") else { return }
        let caret = (trimmedEnd as NSString).length - 1
        var markerStart = caret
        while markerStart > 0, ns.character(at: markerStart - 1) == 0x20 { markerStart -= 1 }
        line.isDualDialogue = true
        line.trailingMarkerRange = NSRange(location: markerStart, length: ns.length - markerStart)
    }

    /// Splits on `\n` only; the result always has `count("\n") + 1` lines, matching
    /// the paragraphs of an `NSTextStorage` (including the empty last paragraph).
    public static func lineRanges(in ns: NSString) -> [NSRange] {
        var result: [NSRange] = []
        let length = ns.length
        var location = 0
        while true {
            let found = ns.range(of: "\n", options: .literal, range: NSRange(location: location, length: length - location))
            if found.location == NSNotFound {
                result.append(NSRange(location: location, length: length - location))
                break
            }
            result.append(NSRange(location: location, length: found.location - location))
            location = found.location + 1
        }
        return result
    }

    // MARK: - Structure

    static let defaultTimes = ["DAY", "NIGHT", "MORNING", "EVENING", "CONTINUOUS", "LATER", "MOMENTS LATER", "SAME"]

    static func assemble(lines: [ScriptLine], titlePage: [TitlePageField], ns: NSString) -> ParsedScript {
        var scenes: [ScriptScene] = []
        var sections: [ScriptSection] = []
        var characterCounts: [String: Int] = [:]
        var characterOrder: [String] = []
        var locationCounts: [String: Int] = [:]
        var locationOrder: [String] = []
        var times: [String] = []

        for (i, line) in lines.enumerated() {
            switch line.type {
            case .sceneHeading:
                scenes.append(ScriptScene(index: scenes.count, lineIndex: i, heading: line.displayText.uppercased(),
                                    sceneNumber: line.sceneNumber, range: line.range, synopses: [],
                                    preview: "", characters: [], lineRange: i...i))
                let (location, time) = splitHeading(line.displayText)
                if let location, !location.isEmpty {
                    if locationCounts[location] == nil { locationOrder.append(location) }
                    locationCounts[location, default: 0] += 1
                }
                if let time, !time.isEmpty, !times.contains(time) { times.append(time) }
            case .section:
                sections.append(ScriptSection(lineIndex: i, title: line.displayText, depth: line.sectionDepth))
            case .character:
                let name = characterName(from: line.displayText).uppercased()
                guard !name.isEmpty else { break }
                if characterCounts[name] == nil { characterOrder.append(name) }
                characterCounts[name, default: 0] += 1
            default:
                break
            }
        }

        // Scene extents & contents.
        let boundaries = Set(lines.indices.filter { lines[$0].type == .sceneHeading || lines[$0].type == .section })
        for s in scenes.indices {
            let first = scenes[s].lineIndex
            var last = first
            var j = first + 1
            var synopses: [String] = []
            var preview = ""
            var cast: [String] = []
            while j < lines.count, !boundaries.contains(j) {
                let line = lines[j]
                switch line.type {
                case .synopsis:
                    synopses.append(line.displayText)
                case .action where preview.isEmpty:
                    preview = line.displayText
                case .character:
                    let name = characterName(from: line.displayText).uppercased()
                    if !name.isEmpty, !cast.contains(name) { cast.append(name) }
                default: break
                }
                last = j
                j += 1
            }
            let startLoc = lines[first].range.location
            let endLoc = j < lines.count ? lines[j].range.location : ns.length
            scenes[s].range = NSRange(location: startLoc, length: endLoc - startLoc)
            scenes[s].lineRange = first...last
            scenes[s].synopses = synopses
            scenes[s].preview = preview
            scenes[s].characters = cast
        }

        let characters = characterOrder.enumerated()
            .sorted { (a, b) in
                let ca = characterCounts[a.element]!, cb = characterCounts[b.element]!
                return ca != cb ? ca > cb : a.offset < b.offset
            }
            .map(\.element)
        let locations = locationOrder.enumerated()
            .sorted { (a, b) in
                let ca = locationCounts[a.element]!, cb = locationCounts[b.element]!
                return ca != cb ? ca > cb : a.offset < b.offset
            }
            .map(\.element)
        var allTimes = times
        for t in defaultTimes where !allTimes.contains(t) { allTimes.append(t) }

        return ParsedScript(lines: lines, titlePage: titlePage, scenes: scenes, sections: sections,
                            characters: characters, locations: locations, timesOfDay: allTimes)
    }

    /// `INT. KITCHEN - NIGHT` → (`KITCHEN`, `NIGHT`)
    public static func splitHeading(_ heading: String) -> (location: String?, time: String?) {
        var body = heading.uppercased()
        for prefix in sceneHeadingPrefixes where body.hasPrefix(prefix) {
            body = String(body.dropFirst(prefix.count))
            break
        }
        body = body.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard !body.isEmpty else { return (nil, nil) }
        if let dash = body.range(of: " - ", options: .backwards) {
            let loc = body[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
            let time = body[dash.upperBound...].trimmingCharacters(in: .whitespaces)
            return (loc, time)
        }
        return (body, nil)
    }
}
