import Foundation

public struct InlineStyle: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let bold = InlineStyle(rawValue: 1 << 0)
    public static let italic = InlineStyle(rawValue: 1 << 1)
    public static let underline = InlineStyle(rawValue: 1 << 2)
}

/// Text with per-character emphasis, markup removed.
public struct StyledText: Sendable, Equatable {
    public var string: String
    /// One entry per UTF-16 unit of `string`.
    public var styles: [InlineStyle]

    public init(string: String, styles: [InlineStyle]) {
        self.string = string
        self.styles = styles
    }

    public init(plain: String) {
        self.string = plain
        self.styles = Array(repeating: [], count: (plain as NSString).length)
    }

    public var length: Int { styles.count }

    public func substring(_ range: NSRange) -> StyledText {
        let ns = string as NSString
        return StyledText(string: ns.substring(with: range),
                          styles: Array(styles[range.location..<(range.location + range.length)]))
    }

    /// Contiguous runs of identical style.
    public var runs: [(range: NSRange, style: InlineStyle)] {
        var result: [(NSRange, InlineStyle)] = []
        var start = 0
        while start < styles.count {
            var end = start + 1
            while end < styles.count, styles[end] == styles[start] { end += 1 }
            result.append((NSRange(location: start, length: end - start), styles[start]))
            start = end
        }
        return result
    }

    public func uppercased() -> StyledText {
        let upper = string.uppercased()
        // Uppercasing can change length for a few scripts (ß → SS); fall back to plain styles then.
        if (upper as NSString).length == styles.count {
            return StyledText(string: upper, styles: styles)
        }
        return StyledText(plain: upper)
    }
}

/// Fountain emphasis: `*italic*`, `**bold**`, `***bold italic***`, `_underline_`, `\*` escapes.
public enum InlineMarkup {
    public struct Result: Sendable {
        /// Style per UTF-16 unit of the *source* text.
        public var styles: [InlineStyle]
        /// Ranges (in the source) of markup characters to hide or dim.
        public var markerRanges: [NSRange]
    }

    public static func analyze(_ text: String) -> Result {
        let u = Array(text.utf16)
        var styles = Array(repeating: InlineStyle(), count: u.count)
        var markers: [NSRange] = []
        let star: UInt16 = 0x2A, underscore: UInt16 = 0x5F, backslash: UInt16 = 0x5C

        struct Token { var location: Int; var length: Int; var kind: InlineStyle }
        var tokens: [Token] = []
        var i = 0
        while i < u.count {
            let c = u[i]
            if c == backslash, i + 1 < u.count, u[i + 1] == star || u[i + 1] == underscore {
                markers.append(NSRange(location: i, length: 1))
                i += 2
                continue
            }
            if c == star {
                var run = 0
                while i + run < u.count, u[i + run] == star { run += 1 }
                let take = min(run, 3)
                let kind: InlineStyle = take == 3 ? [.bold, .italic] : (take == 2 ? .bold : .italic)
                tokens.append(Token(location: i, length: take, kind: kind))
                i += run
                continue
            }
            if c == underscore {
                tokens.append(Token(location: i, length: 1, kind: .underline))
                i += 1
                continue
            }
            i += 1
        }

        // Pair tokens of the same kind, nearest first.
        var open: [UInt8: Token] = [:]
        for token in tokens {
            let key = token.kind.rawValue
            if let opener = open[key] {
                let contentStart = opener.location + opener.length
                let contentEnd = token.location
                if contentEnd > contentStart {
                    for k in contentStart..<contentEnd { styles[k].formUnion(token.kind) }
                    markers.append(NSRange(location: opener.location, length: opener.length))
                    markers.append(NSRange(location: token.location, length: token.length))
                }
                open[key] = nil
            } else {
                open[key] = token
            }
        }
        markers.sort { $0.location < $1.location }
        return Result(styles: styles, markerRanges: markers)
    }

    /// Ranges of inline notes `[[…]]` and inline boneyard `/*…*/` within a line.
    public static func hiddenRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var result: [NSRange] = []
        for (open, close) in [("[[", "]]"), ("/*", "*/")] {
            var search = NSRange(location: 0, length: ns.length)
            while search.length > 0 {
                let o = ns.range(of: open, options: .literal, range: search)
                guard o.location != NSNotFound else { break }
                let afterOpen = o.location + o.length
                let c = ns.range(of: close, options: .literal, range: NSRange(location: afterOpen, length: ns.length - afterOpen))
                guard c.location != NSNotFound else { break }
                let r = NSRange(location: o.location, length: c.location + c.length - o.location)
                result.append(r)
                let next = r.location + r.length
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        return result.sorted { $0.location < $1.location }
    }

    /// The printable form of a span of source text: notes removed, emphasis applied,
    /// markup removed, whitespace collapsed at the ends.
    public static func printable(_ text: String) -> StyledText {
        let ns = text as NSString
        let analysis = analyze(text)
        var hidden = IndexSet()
        for r in hiddenRanges(in: text) { hidden.insert(integersIn: r.location..<(r.location + r.length)) }
        for r in analysis.markerRanges { hidden.insert(integersIn: r.location..<(r.location + r.length)) }

        var units: [UInt16] = []
        var styles: [InlineStyle] = []
        units.reserveCapacity(ns.length)
        for k in 0..<ns.length where !hidden.contains(k) {
            units.append(ns.character(at: k))
            styles.append(analysis.styles[k])
        }
        var string = String(utf16CodeUnits: units, count: units.count)
        // Trim ends (keep styles aligned).
        var lead = 0
        let u = Array(string.utf16)
        while lead < u.count, u[lead] == 0x20 || u[lead] == 0x09 { lead += 1 }
        var trail = u.count
        while trail > lead, u[trail - 1] == 0x20 || u[trail - 1] == 0x09 { trail -= 1 }
        if lead > 0 || trail < u.count {
            string = String(utf16CodeUnits: Array(u[lead..<trail]), count: trail - lead)
            styles = Array(styles[lead..<trail])
        }
        return StyledText(string: string, styles: styles)
    }
}
