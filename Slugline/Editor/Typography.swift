import AppKit
import CoreText
import SluglineKit

/// Fonts, colors and metrics for the writing surface.
enum Typography {
    /// Registers the bundled Courier Prime faces with this process (idempotent).
    static func registerFonts() {
        guard !registered else { return }
        registered = true
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    private static var registered = false

    static func font(size: CGFloat, style: InlineStyle = []) -> NSFont {
        let name: String
        switch (style.contains(.bold), style.contains(.italic)) {
        case (true, true): name = "CourierPrime-BoldItalic"
        case (true, false): name = "CourierPrime-Bold"
        case (false, true): name = "CourierPrime-Italic"
        default: name = "CourierPrime-Regular"
        }
        if let f = NSFont(name: name, size: size) { return f }
        let base = NSFont(name: "Courier", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        var traits: NSFontDescriptor.SymbolicTraits = []
        if style.contains(.bold) { traits.insert(.bold) }
        if style.contains(.italic) { traits.insert(.italic) }
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits), size: size) ?? base
    }

    /// Width of one character cell of the screenplay font.
    static func characterWidth(size: CGFloat) -> CGFloat {
        let f = font(size: size)
        return ("M" as NSString).size(withAttributes: [.font: f]).width
    }

    /// The structural (non-script) font for sections and synopses.
    static func structureFont(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        var font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        if italic {
            font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
        }
        return font
    }

    // MARK: Colors (dynamic for light/dark)

    static let ink = NSColor.textColor
    static let quietInk = NSColor.secondaryLabelColor
    static let markup = NSColor.tertiaryLabelColor
    static let ghost = NSColor.placeholderTextColor
    static let note = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.95, green: 0.80, blue: 0.45, alpha: 1)
            : NSColor(srgbRed: 0.62, green: 0.45, blue: 0.08, alpha: 1)
    }
    static let paper = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : NSColor(srgbRed: 0.995, green: 0.992, blue: 0.985, alpha: 1)
    }
    static let alternativeTint = NSColor.controlAccentColor
}
