import CoreGraphics
import CoreText
import Foundation

/// Renders a paginated screenplay to an industry-format PDF (US Letter, 12pt Courier).
public enum PDFRenderer {
    public struct Fonts: @unchecked Sendable {
        public var regular: CTFont
        public var bold: CTFont
        public var italic: CTFont
        public var boldItalic: CTFont

        /// Courier Prime if it's registered with the process (the app bundles it), else Courier.
        public static func screenplay(size: CGFloat = 12) -> Fonts {
            func font(_ names: [String]) -> CTFont {
                for name in names {
                    let f = CTFontCreateWithName(name as CFString, size, nil)
                    if (CTFontCopyPostScriptName(f) as String) == name { return f }
                }
                return CTFontCreateWithName("Courier" as CFString, size, nil)
            }
            return Fonts(
                regular: font(["CourierPrime-Regular", "CourierPrime", "Courier"]),
                bold: font(["CourierPrime-Bold", "Courier-Bold"]),
                italic: font(["CourierPrime-Italic", "Courier-Oblique"]),
                boldItalic: font(["CourierPrime-BoldItalic", "Courier-BoldOblique"])
            )
        }

        func font(for style: InlineStyle) -> CTFont {
            switch (style.contains(.bold), style.contains(.italic)) {
            case (true, true): boldItalic
            case (true, false): bold
            case (false, true): italic
            default: regular
            }
        }
    }

    public struct Options: Sendable {
        public var includeTitlePage = true
        public var includeSceneNumbers = true
        public init() {}
    }

    static let pageWidth: CGFloat = 612   // 8.5in
    static let pageHeight: CGFloat = 792  // 11in
    static let leftMargin: CGFloat = 108  // 1.5in
    static let topMargin: CGFloat = 72    // 1in
    static let lineHeight: CGFloat = 12   // 6 lines per inch
    static let charWidth: CGFloat = 7.2   // 10 chars per inch

    public static func render(_ script: PaginatedScript, fonts: Fonts = .screenplay(), options: Options = Options()) -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return Data() }

        if options.includeTitlePage, !script.titlePage.isEmpty {
            ctx.beginPDFPage(nil)
            drawTitlePage(script.titlePage, in: ctx, fonts: fonts)
            ctx.endPDFPage()
        }

        for page in script.pages {
            ctx.beginPDFPage(nil)
            if page.number > 1 {
                drawText(StyledText(plain: "\(page.number)."), x: nil, rightEdge: 540, row: -3, in: ctx, fonts: fonts)
            }
            for (row, line) in page.lines.enumerated() where !line.isBlank {
                let x: CGFloat
                let textWidth = CGFloat((line.text.string as NSString).length) * charWidth
                switch line.layout {
                case .left:
                    x = leftMargin + CGFloat(line.indent) * charWidth
                case .right:
                    x = leftMargin + 60 * charWidth - textWidth
                case .center:
                    x = leftMargin + (60 * charWidth - textWidth) / 2
                }
                drawText(line.text, x: x, rightEdge: nil, row: row, in: ctx, fonts: fonts)
                if options.includeSceneNumbers, let number = line.sceneNumber {
                    let numberWidth = CGFloat((number as NSString).length) * charWidth
                    drawText(StyledText(plain: number), x: leftMargin - 36 - numberWidth, rightEdge: nil, row: row, in: ctx, fonts: fonts)
                    drawText(StyledText(plain: number), x: 548, rightEdge: nil, row: row, in: ctx, fonts: fonts)
                }
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    static func baseline(forRow row: Int) -> CGFloat {
        // Row 0 sits just under the 1" top margin.
        pageHeight - topMargin - CGFloat(row) * lineHeight - 9.5
    }

    static func attributed(_ text: StyledText, fonts: Fonts) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text.string)
        for run in text.runs {
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): fonts.font(for: run.style),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ]
            if run.style.contains(.underline) {
                attrs[NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue
            }
            result.setAttributes(attrs, range: run.range)
        }
        return result
    }

    static func drawText(_ text: StyledText, x: CGFloat?, rightEdge: CGFloat?, row: Int, in ctx: CGContext, fonts: Fonts) {
        guard text.length > 0 else { return }
        let line = CTLineCreateWithAttributedString(attributed(text, fonts: fonts))
        var originX = x ?? 0
        if let rightEdge {
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            originX = rightEdge - CGFloat(width)
        }
        ctx.textPosition = CGPoint(x: originX, y: baseline(forRow: row))
        CTLineDraw(line, ctx)
    }

    static func drawTitlePage(_ fields: [TitlePageField], in ctx: CGContext, fonts: Fonts) {
        func values(_ keys: [String]) -> [String] {
            fields.filter { keys.contains($0.key.lowercased()) }
                .flatMap { $0.value.components(separatedBy: "\n") }
                .map { InlineMarkup.printable($0).string }
        }
        func centered(_ text: String, row: Int, style: InlineStyle = []) {
            let styled = StyledText(string: text, styles: Array(repeating: style, count: (text as NSString).length))
            let width = CGFloat((text as NSString).length) * charWidth
            drawText(styled, x: (pageWidth - width) / 2, rightEdge: nil, row: row, in: ctx, fonts: fonts)
        }

        var row = 18
        for title in values(["title"]) {
            let analysis = InlineMarkup.printable(title)
            let width = CGFloat(analysis.length) * charWidth
            drawText(analysis.uppercased(), x: (pageWidth - width) / 2, rightEdge: nil, row: row, in: ctx, fonts: fonts)
            row += 1
        }
        row += 3
        let credit = values(["credit"]).first ?? (values(["author", "authors"]).isEmpty ? nil : "Written by")
        if let credit { centered(credit, row: row); row += 2 }
        for author in values(["author", "authors"]) { centered(author, row: row); row += 1 }
        if let source = values(["source"]).first { row += 2; centered(source, row: row) }

        let contact = values(["contact"])
        var bottomRow = Paginator.linesPerPage - contact.count
        for line in contact {
            drawText(StyledText(plain: line), x: leftMargin, rightEdge: nil, row: bottomRow, in: ctx, fonts: fonts)
            bottomRow += 1
        }
        let draft = values(["draft date", "date"])
        var draftRow = Paginator.linesPerPage - draft.count
        for line in draft {
            drawText(StyledText(plain: line), x: nil, rightEdge: 540, row: draftRow, in: ctx, fonts: fonts)
            draftRow += 1
        }
    }
}
