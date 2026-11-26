import AppKit
import SluglineKit

/// Geometry of the writing column for a given font size.
struct EditorMetrics: Equatable {
    var fontSize: CGFloat
    var charWidth: CGFloat
    var lineSpacing: CGFloat

    init(fontSize: CGFloat) {
        self.fontSize = fontSize
        self.charWidth = Typography.characterWidth(size: fontSize)
        self.lineSpacing = (fontSize * 0.42).rounded()
    }

    /// The 6" printable column: 60 characters.
    var columnWidth: CGFloat { charWidth * 60 }
}

/// Applies screenplay formatting to the text storage. Styling is purely visual:
/// the characters themselves are always plain Fountain.
@MainActor
enum ScreenplayStyler {
    static let alternativeKey = NSAttributedString.Key("SluglineAlternative")

    private static var paragraphCache: [String: NSParagraphStyle] = [:]

    static func paragraphStyle(for type: ElementType, metrics: EditorMetrics) -> NSParagraphStyle {
        let key = "\(type.rawValue)-\(metrics.fontSize)"
        if let cached = paragraphCache[key] { return cached }
        let p = NSMutableParagraphStyle()
        let cw = metrics.charWidth
        let layoutType: ElementType = switch type {
        case .empty, .section, .synopsis, .note, .boneyard, .pageBreak, .titlePage: .action
        default: type
        }
        let layout = ElementLayout.layout(for: layoutType)
        p.firstLineHeadIndent = cw * CGFloat(layout.indent)
        p.headIndent = cw * CGFloat(layout.indent)
        // A hair of slack so a full-width line of N characters doesn't wrap early.
        p.tailIndent = cw * CGFloat(layout.indent + layout.width) + 0.5
        switch layout.alignment {
        case .left: p.alignment = .left
        case .right:
            p.alignment = .right
            p.firstLineHeadIndent = 0
            p.headIndent = 0
            p.tailIndent = cw * 60 + 0.5
        case .center:
            p.alignment = .center
        }
        p.lineSpacing = metrics.lineSpacing
        p.lineBreakMode = .byWordWrapping
        if type == .section {
            p.paragraphSpacingBefore = metrics.lineSpacing
        }
        paragraphCache[key] = p
        return p
    }

    static func baseFont(for type: ElementType, metrics: EditorMetrics) -> NSFont {
        switch type {
        case .sceneHeading: Typography.font(size: metrics.fontSize, style: .bold)
        case .section: Typography.structureFont(size: metrics.fontSize + 1, bold: true)
        case .synopsis: Typography.structureFont(size: metrics.fontSize - 1, italic: true)
        case .lyrics: Typography.font(size: metrics.fontSize, style: .italic)
        default: Typography.font(size: metrics.fontSize)
        }
    }

    static func baseColor(for type: ElementType) -> NSColor {
        switch type {
        case .section, .synopsis, .titlePage: Typography.quietInk
        case .note: Typography.note
        case .boneyard, .pageBreak: Typography.markup
        default: Typography.ink
        }
    }

    static func typingAttributes(for type: ElementType, metrics: EditorMetrics) -> [NSAttributedString.Key: Any] {
        [
            .font: baseFont(for: type, metrics: metrics),
            .foregroundColor: baseColor(for: type),
            .paragraphStyle: paragraphStyle(for: type, metrics: metrics),
        ]
    }

    /// Restyle specific lines. `overrides` lets an empty line borrow a style
    /// (e.g. the writer pressed Tab to start a character cue).
    static func style(lines indices: some Sequence<Int>, in parsed: ParsedScript, storage: NSTextStorage,
                      metrics: EditorMetrics, overrides: [Int: ElementType]) {
        let length = storage.length
        for i in indices where i >= 0 && i < parsed.lines.count {
            let line = parsed.lines[i]
            let type = (line.range.length == 0 ? overrides[i] : nil) ?? line.type
            // Include the trailing newline so the paragraph style covers the whole paragraph.
            var full = line.range
            if full.location + full.length < length { full.length += 1 }
            guard full.location + full.length <= length else { continue }

            storage.removeAttribute(.underlineStyle, range: full)
            storage.removeAttribute(.strikethroughStyle, range: full)
            storage.removeAttribute(.backgroundColor, range: full)
            storage.addAttributes(typingAttributes(for: type, metrics: metrics), range: full)
            guard line.range.length > 0 else { continue }

            let base = line.range.location
            // Inline emphasis (not in structure lines, which use the system font).
            if type != .section, type != .synopsis, type != .boneyard {
                let analysis = InlineMarkup.analyze(line.text)
                var k = 0
                while k < analysis.styles.count {
                    let style = analysis.styles[k]
                    var end = k + 1
                    while end < analysis.styles.count, analysis.styles[end] == style { end += 1 }
                    if !style.isEmpty {
                        let r = NSRange(location: base + k, length: end - k)
                        let headingBold: InlineStyle = type == .sceneHeading ? .bold : []
                        storage.addAttribute(.font, value: Typography.font(size: metrics.fontSize, style: style.union(headingBold)), range: r)
                        if style.contains(.underline) {
                            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: r)
                        }
                    }
                    k = end
                }
                for marker in analysis.markerRanges {
                    storage.addAttribute(.foregroundColor, value: Typography.markup, range: NSRange(location: base + marker.location, length: marker.length))
                }
                for hidden in InlineMarkup.hiddenRanges(in: line.text) {
                    let r = NSRange(location: base + hidden.location, length: hidden.length)
                    let isNote = (line.text as NSString).substring(with: hidden).hasPrefix("[[")
                    storage.addAttribute(.foregroundColor, value: isNote ? Typography.note : Typography.markup, range: r)
                }
            }
            if line.leadingMarkerLength > 0 {
                storage.addAttribute(.foregroundColor, value: Typography.markup,
                                     range: NSRange(location: base, length: min(line.leadingMarkerLength, line.range.length)))
            }
            if let trailing = line.trailingMarkerRange, trailing.location + trailing.length <= line.range.length {
                storage.addAttribute(.foregroundColor, value: Typography.markup,
                                     range: NSRange(location: base + trailing.location, length: trailing.length))
            }
            if type == .titlePage, let colon = line.text.firstIndex(of: ":") {
                let keyLength = line.text.utf16.distance(from: line.text.startIndex, to: colon) + 1
                storage.addAttribute(.foregroundColor, value: Typography.markup, range: NSRange(location: base, length: keyLength))
            }
        }
    }
}
