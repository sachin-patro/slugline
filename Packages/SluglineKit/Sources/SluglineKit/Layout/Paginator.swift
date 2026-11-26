import Foundation

/// Industry-standard screenplay geometry, in characters of 12pt Courier (10 per inch)
/// measured from the 1.5" left margin.
public struct ElementLayout: Sendable {
    public enum Alignment: Sendable { case left, right, center }
    public var indent: Int
    public var width: Int
    public var alignment: Alignment = .left
    public var uppercase = false
    public var italic = false

    public static func layout(for type: ElementType) -> ElementLayout {
        switch type {
        case .sceneHeading: ElementLayout(indent: 0, width: 60, uppercase: true)
        case .action: ElementLayout(indent: 0, width: 60)
        case .character: ElementLayout(indent: 22, width: 38, uppercase: true)
        case .parenthetical: ElementLayout(indent: 16, width: 25)
        case .dialogue: ElementLayout(indent: 10, width: 35)
        case .lyrics: ElementLayout(indent: 10, width: 35, italic: true)
        case .transition: ElementLayout(indent: 40, width: 20, alignment: .right, uppercase: true)
        case .centered: ElementLayout(indent: 0, width: 60, alignment: .center)
        default: ElementLayout(indent: 0, width: 60)
        }
    }
}

/// A single printed row on a page.
public struct PrintLine: Sendable, Equatable {
    public var text: StyledText
    public var type: ElementType
    public var layout: ElementLayout.Alignment
    public var indent: Int
    public var width: Int
    /// Source line this row came from (nil for generated rows like `(MORE)`).
    public var sourceLine: Int?
    public var sceneNumber: String?

    public static func blank() -> PrintLine {
        PrintLine(text: StyledText(plain: ""), type: .empty, layout: .left, indent: 0, width: 60, sourceLine: nil)
    }

    public var isBlank: Bool { type == .empty }
}

public struct Page: Sendable {
    public var number: Int
    public var lines: [PrintLine]
}

public struct PaginatedScript: Sendable {
    public var pages: [Page]
    public var titlePage: [TitlePageField]
    /// Source line index → page number (1-based) for every printable line.
    public var pageForLine: [Int: Int]

    public var pageCount: Int { pages.count }

    /// The page on which a source line prints, or the nearest earlier printed line's page.
    public func page(forLine line: Int) -> Int {
        if let p = pageForLine[line] { return p }
        var l = line
        while l >= 0 {
            if let p = pageForLine[l] { return p }
            l -= 1
        }
        return 1
    }
}

public enum Paginator {
    public static let linesPerPage = 54

    /// One unit of layout: an action paragraph, a dialogue block, a heading, …
    struct Block {
        var type: ElementType
        var lines: [PrintLine]
        var spacingBefore: Int
        var forcesPageBreak = false
        var characterName: String?
    }

    public static func paginate(_ script: ParsedScript, linesPerPage: Int = linesPerPage) -> PaginatedScript {
        let blocks = makeBlocks(script)
        var pages: [Page] = []
        var current: [PrintLine] = []
        var pageForLine: [Int: Int] = [:]

        func flush() {
            // Trim trailing blanks.
            while let last = current.last, last.isBlank { current.removeLast() }
            pages.append(Page(number: pages.count + 1, lines: current))
            current = []
        }
        func remaining() -> Int { linesPerPage - current.count }
        func place(_ lines: [PrintLine], spacing: Int) {
            if !current.isEmpty {
                for _ in 0..<spacing { current.append(.blank()) }
            }
            for line in lines {
                if let src = line.sourceLine, pageForLine[src] == nil { pageForLine[src] = pages.count + 1 }
                current.append(line)
            }
        }

        var b = 0
        while b < blocks.count {
            let block = blocks[b]
            defer { b += 1 }
            if block.forcesPageBreak {
                if !current.isEmpty { flush() }
                continue
            }
            let spacing = current.isEmpty ? 0 : block.spacingBefore
            let needed = spacing + block.lines.count

            // Keep scene headings with at least two lines of what follows.
            if block.type == .sceneHeading, b + 1 < blocks.count, !blocks[b + 1].forcesPageBreak {
                let next = blocks[b + 1]
                let follow = min(2, next.lines.count) + next.spacingBefore
                if needed + follow > remaining(), !current.isEmpty {
                    flush()
                }
                place(block.lines, spacing: current.isEmpty ? 0 : block.spacingBefore)
                continue
            }

            if needed <= remaining() {
                place(block.lines, spacing: spacing)
                continue
            }

            var lines = block.lines
            switch block.type {
            case .action, .centered, .lyrics:
                while !lines.isEmpty {
                    let spacingNow = current.isEmpty ? 0 : block.spacingBefore
                    let available = remaining() - spacingNow
                    if lines.count <= available {
                        place(lines, spacing: spacingNow)
                        lines = []
                    } else if available >= 2, lines.count - available >= 2 || current.isEmpty {
                        let take = current.isEmpty ? available : min(available, lines.count - 2)
                        place(Array(lines.prefix(take)), spacing: spacingNow)
                        lines.removeFirst(take)
                        flush()
                    } else if current.isEmpty {
                        // Degenerate: page can't fit 2 lines; force progress.
                        place(Array(lines.prefix(max(available, 1))), spacing: 0)
                        lines.removeFirst(max(available, 1))
                        flush()
                    } else {
                        flush()
                    }
                }
            case .character:
                // Dialogue block: lines[0] is the cue.
                let cueName = block.characterName ?? lines[0].text.string
                while !lines.isEmpty {
                    let spacingNow = current.isEmpty ? 0 : block.spacingBefore
                    let available = remaining() - spacingNow
                    if lines.count <= available {
                        place(lines, spacing: spacingNow)
                        lines = []
                        break
                    }
                    // Need cue + 2 lines + (MORE) to split here.
                    let maxTake = available - 1
                    if maxTake >= 3 {
                        var take = maxTake
                        // Prefer a sentence boundary.
                        var k = maxTake
                        while k >= 3 {
                            let text = lines[k - 1].text.string
                            if lines[k - 1].type == .dialogue, let last = text.last, ".?!—-…".contains(last) {
                                take = k
                                break
                            }
                            k -= 1
                        }
                        // Never end a page on a parenthetical.
                        while take > 2, lines[take - 1].type == .parenthetical { take -= 1 }
                        if take >= 2, take < lines.count {
                            var chunk = Array(lines.prefix(take))
                            chunk.append(generated("(MORE)", indent: 22, type: .character))
                            place(chunk, spacing: spacingNow)
                            lines.removeFirst(take)
                            flush()
                            let contd = generated("\(cueName) (CONT'D)", indent: 22, type: .character)
                            lines.insert(contd, at: 0)
                            continue
                        }
                    }
                    if current.isEmpty {
                        // Block taller than a page with no good split; hard split.
                        let take = max(available - 1, 2)
                        var chunk = Array(lines.prefix(take))
                        chunk.append(generated("(MORE)", indent: 22, type: .character))
                        place(chunk, spacing: 0)
                        lines.removeFirst(min(take, lines.count))
                        flush()
                        lines.insert(generated("\(cueName) (CONT'D)", indent: 22, type: .character), at: 0)
                        continue
                    }
                    flush()
                }
            default:
                if !current.isEmpty { flush() }
                place(lines, spacing: 0)
            }
        }
        if !current.isEmpty || pages.isEmpty { flush() }
        return PaginatedScript(pages: pages, titlePage: script.titlePage, pageForLine: pageForLine)
    }

    static func generated(_ text: String, indent: Int, type: ElementType) -> PrintLine {
        PrintLine(text: StyledText(plain: text), type: type, layout: .left, indent: indent, width: 38, sourceLine: nil)
    }

    static func makeBlocks(_ script: ParsedScript) -> [Block] {
        var blocks: [Block] = []
        let lines = script.lines
        var i = 0
        while i < lines.count {
            let line = lines[i]
            switch line.type {
            case .pageBreak:
                blocks.append(Block(type: .pageBreak, lines: [], spacingBefore: 0, forcesPageBreak: true))
                i += 1
            case .sceneHeading, .transition:
                blocks.append(Block(type: line.type, lines: wrap(line, index: i), spacingBefore: 1))
                i += 1
            case .action, .centered, .lyrics:
                var rows: [PrintLine] = []
                let type = line.type
                var j = i
                while j < lines.count, lines[j].type == type {
                    rows += wrap(lines[j], index: j)
                    j += 1
                }
                if !rows.isEmpty {
                    blocks.append(Block(type: type, lines: rows, spacingBefore: 1))
                }
                i = j
            case .character:
                var rows = wrap(line, index: i)
                var j = i + 1
                while j < lines.count, lines[j].type == .dialogue || lines[j].type == .parenthetical || lines[j].type == .lyrics || lines[j].type == .note {
                    if lines[j].type != .note { rows += wrap(lines[j], index: j) }
                    j += 1
                }
                let name = FountainParser.characterName(from: line.displayText).uppercased()
                blocks.append(Block(type: .character, lines: rows, spacingBefore: 1, characterName: name))
                i = j
            case .dialogue, .parenthetical:
                // Orphaned dialogue (no cue) — print as dialogue.
                blocks.append(Block(type: .action, lines: wrap(line, index: i), spacingBefore: 1))
                i += 1
            default:
                i += 1
            }
        }
        return blocks
    }

    /// Wrap a source line into printed rows.
    static func wrap(_ line: ScriptLine, index: Int) -> [PrintLine] {
        let layout = ElementLayout.layout(for: line.type)
        var styled = InlineMarkup.printable(line.displayText)
        if layout.uppercase { styled = styled.uppercased() }
        if layout.italic {
            styled.styles = styled.styles.map { $0.union(.italic) }
        }
        if line.type == .action, line.text.trimmingCharacters(in: .whitespaces).isEmpty == false,
           styled.length == 0 {
            return []
        }
        let pieces = wrapRanges(styled.string, width: layout.width)
        return pieces.map { r in
            PrintLine(text: styled.substring(r), type: line.type, layout: layout.alignment,
                      indent: layout.indent, width: layout.width, sourceLine: index,
                      sceneNumber: line.type == .sceneHeading ? line.sceneNumber : nil)
        }
    }

    /// Greedy word-wrap of monospaced text into ranges no wider than `width`.
    public static func wrapRanges(_ text: String, width: Int) -> [NSRange] {
        let u = Array(text.utf16)
        guard !u.isEmpty else { return [NSRange(location: 0, length: 0)] }
        var result: [NSRange] = []
        var start = 0
        while start < u.count {
            // Skip leading spaces on continuation rows.
            if !result.isEmpty { while start < u.count, u[start] == 0x20 { start += 1 } }
            if start >= u.count { break }
            if u.count - start <= width {
                result.append(NSRange(location: start, length: u.count - start))
                break
            }
            var breakAt = -1
            var k = start + width
            while k > start {
                if u[k] == 0x20 { breakAt = k; break }
                if u[k - 1] == 0x2D { breakAt = k; break } // after a hyphen
                k -= 1
            }
            if breakAt <= start { breakAt = start + width } // hard break a very long word
            var end = breakAt
            while end > start, u[end - 1] == 0x20 { end -= 1 }
            result.append(NSRange(location: start, length: end - start))
            start = breakAt
        }
        return result
    }
}
