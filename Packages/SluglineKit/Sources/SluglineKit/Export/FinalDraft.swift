import Foundation

/// Final Draft (`.fdx`) interchange, so scripts can travel to and from the $300 app.
public enum FinalDraft {
    // MARK: Export

    public static func export(_ script: ParsedScript) -> String {
        var out = #"<?xml version="1.0" encoding="UTF-8" standalone="no" ?>"# + "\n"
        out += #"<FinalDraft DocumentType="Script" Template="No" Version="5">"# + "\n<Content>\n"
        var pendingPageBreak = false
        for line in script.lines {
            let type: String
            var attributes = ""
            switch line.type {
            case .sceneHeading: type = "Scene Heading"
                if let n = line.sceneNumber { attributes += " Number=\"\(escape(n))\"" }
            case .action: type = "Action"
            case .character: type = "Character"
            case .parenthetical: type = "Parenthetical"
            case .dialogue, .lyrics: type = "Dialogue"
            case .transition: type = "Transition"
            case .centered: type = "Action"; attributes += " Alignment=\"Center\""
            case .pageBreak: pendingPageBreak = true; continue
            default: continue
            }
            if pendingPageBreak { attributes += " StartsNewPage=\"Yes\""; pendingPageBreak = false }
            var styled = InlineMarkup.printable(line.displayText)
            if line.type == .lyrics { styled.styles = styled.styles.map { $0.union(.italic) } }
            if line.type == .action, styled.length == 0 { continue }
            out += "  <Paragraph Type=\"\(type)\"\(attributes)>" + texts(styled) + "</Paragraph>\n"
        }
        out += "</Content>\n"
        if !script.titlePage.isEmpty {
            out += "<TitlePage>\n<Content>\n"
            for field in script.titlePage {
                let key = field.key.lowercased()
                let alignment = (key == "contact" || key == "draft date" || key == "date") ? "Left" : "Center"
                for value in field.value.components(separatedBy: "\n") {
                    out += "  <Paragraph Alignment=\"\(alignment)\" Type=\"Text\">" + texts(InlineMarkup.printable(value)) + "</Paragraph>\n"
                }
                out += "  <Paragraph Type=\"Text\"><Text></Text></Paragraph>\n"
            }
            out += "</Content>\n</TitlePage>\n"
        }
        out += "</FinalDraft>\n"
        return out
    }

    static func texts(_ styled: StyledText) -> String {
        guard styled.length > 0 else { return "<Text></Text>" }
        let ns = styled.string as NSString
        return styled.runs.map { run in
            var names: [String] = []
            if run.style.contains(.bold) { names.append("Bold") }
            if run.style.contains(.italic) { names.append("Italic") }
            if run.style.contains(.underline) { names.append("Underline") }
            let styleAttr = names.isEmpty ? "" : " Style=\"\(names.joined(separator: "+"))\""
            return "<Text\(styleAttr)>\(escape(ns.substring(with: run.range)))</Text>"
        }.joined()
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Import

    public enum ImportError: Error, LocalizedError {
        case unreadable
        public var errorDescription: String? { "This doesn't look like a Final Draft file." }
    }

    public static func importFountain(fromFDX data: Data) throws -> String {
        let delegate = FDXParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.sawFinalDraft else { throw ImportError.unreadable }
        return FountainWriter.write(elements: delegate.paragraphs, titlePage: delegate.titleLines)
    }
}

final class FDXParserDelegate: NSObject, XMLParserDelegate {
    var paragraphs: [FountainWriter.Element] = []
    var titleLines: [String] = []
    var sawFinalDraft = false

    private var inTitlePage = false
    private var currentType: String?
    private var currentStartsNewPage = false
    private var currentNumber: String?
    private var currentText = ""
    private var currentRunStyle = ""
    private var runText = ""
    private var inText = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch elementName {
        case "FinalDraft": sawFinalDraft = true
        case "TitlePage": inTitlePage = true
        case "Paragraph":
            currentType = attributes["Type"] ?? "Action"
            if attributes["Alignment"] == "Center", !inTitlePage, currentType == "Action" { currentType = "Centered" }
            currentStartsNewPage = attributes["StartsNewPage"] == "Yes"
            currentNumber = attributes["Number"]
            currentText = ""
        case "Text":
            inText = true
            runText = ""
            currentRunStyle = attributes["Style"] ?? ""
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { runText += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        switch elementName {
        case "TitlePage": inTitlePage = false
        case "Text":
            inText = false
            currentText += FountainWriter.emphasize(runText, style: currentRunStyle)
        case "Paragraph":
            let text = currentText.replacingOccurrences(of: "\t", with: " ")
            if inTitlePage {
                titleLines.append(text)
            } else if let type = currentType {
                if currentStartsNewPage { paragraphs.append(.init(type: .pageBreak, text: "===")) }
                let mapped: ElementType = switch type {
                case "Scene Heading": .sceneHeading
                case "Character": .character
                case "Dialogue": .dialogue
                case "Parenthetical": .parenthetical
                case "Transition": .transition
                case "Centered": .centered
                case "Shot": .sceneHeading
                default: .action
                }
                var element = FountainWriter.Element(type: mapped, text: text)
                element.sceneNumber = currentNumber
                paragraphs.append(element)
            }
            currentType = nil
        default: break
        }
    }
}

/// Writes structured elements back out as valid Fountain, forcing types where
/// the plain text would otherwise be read differently.
public enum FountainWriter {
    public struct Element: Sendable {
        public var type: ElementType
        public var text: String
        public var sceneNumber: String?
        public init(type: ElementType, text: String, sceneNumber: String? = nil) {
            self.type = type
            self.text = text
            self.sceneNumber = sceneNumber
        }
    }

    public static func write(elements: [Element], titlePage: [String] = []) -> String {
        var out = ""
        let cleanTitle = titlePage.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let title = cleanTitle.first {
            out += "Title: \(title)\n"
            let rest = Array(cleanTitle.dropFirst())
            if let byIndex = rest.firstIndex(where: { $0.lowercased().hasPrefix("written by") || $0.lowercased() == "by" }) {
                out += "Credit: \(rest[byIndex])\n"
                if byIndex + 1 < rest.count { out += "Author: \(rest[byIndex + 1])\n" }
            }
            out += "\n"
        }

        var previous: ElementType?
        for element in elements {
            let text = element.text.trimmingCharacters(in: .whitespaces)
            if element.type == .action, text.isEmpty { continue }
            let joinsPrevious = (element.type == .dialogue || element.type == .parenthetical)
                && (previous == .character || previous == .dialogue || previous == .parenthetical)
            if previous != nil {
                out += joinsPrevious ? "\n" : "\n\n"
            }
            out += line(for: element, text: text)
            previous = element.type
        }
        if !out.hasSuffix("\n") { out += "\n" }
        return out
    }

    static func line(for element: Element, text: String) -> String {
        switch element.type {
        case .sceneHeading:
            let number = element.sceneNumber.map { " #\($0)#" } ?? ""
            return (FountainParser.isSceneHeading(text) ? text.uppercased() : "." + text.uppercased()) + number
        case .character:
            return FountainParser.isCharacterCue(text) ? text : "@" + text
        case .transition:
            return FountainParser.isTransition(text.uppercased()) ? text.uppercased() : "> " + text.uppercased()
        case .centered:
            return "> " + text + " <"
        case .parenthetical:
            return text.hasPrefix("(") ? text : "(" + text + ")"
        case .pageBreak:
            return "==="
        case .action:
            // An all-caps action line, or one that looks like a heading, must be forced.
            let looksSpecial = FountainParser.isSceneHeading(text) || FountainParser.isCharacterCue(text) || FountainParser.isTransition(text)
            return looksSpecial ? "!" + text : text
        default:
            return text
        }
    }

    /// Wraps text in Fountain emphasis for an FDX style string like `Bold+Underline`.
    static func emphasize(_ text: String, style: String) -> String {
        guard !style.isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return text }
        var result = text
        let parts = Set(style.split(separator: "+").map(String.init))
        if parts.contains("Bold"), parts.contains("Italic") { result = "***\(result)***" }
        else if parts.contains("Bold") { result = "**\(result)**" }
        else if parts.contains("Italic") { result = "*\(result)*" }
        if parts.contains("Underline") { result = "_\(result)_" }
        return result
    }
}
