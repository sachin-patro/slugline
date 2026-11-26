import Foundation

/// A span of the script that has several interchangeable versions ("alternatives").
/// The active variant's text lives in the script itself; the others wait here.
public struct AlternativeRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// UTF-16 location/length of the active variant in the script body.
    public var location: Int
    public var length: Int
    public var variants: [String]
    public var activeIndex: Int

    public init(id: UUID = UUID(), location: Int, length: Int, variants: [String], activeIndex: Int) {
        self.id = id
        self.location = location
        self.length = length
        self.variants = variants
        self.activeIndex = activeIndex
    }
}

/// Slugline-only data that rides along inside a `.fountain` file.
public struct DocumentMetadata: Codable, Sendable, Equatable {
    public var version: Int = 1
    public var alternatives: [AlternativeRecord] = []

    public init(alternatives: [AlternativeRecord] = []) {
        self.alternatives = alternatives
    }

    public var isEmpty: Bool { alternatives.isEmpty }
}

/// Stores `DocumentMetadata` as a trailing Fountain *boneyard* comment.
///
/// Boneyard (`/* … */`) is ignored by every Fountain app, so files stay fully portable:
/// Highland, Fade In, Beat, etc. will open the script and simply not see the extras.
/// The payload is base64 so script text inside it can never close the comment early.
public enum MetadataCodec {
    static let marker = "/* slugline:v1"

    public static func split(_ fileText: String) -> (body: String, metadata: DocumentMetadata) {
        guard let markerRange = fileText.range(of: marker, options: .backwards) else {
            return (fileText, DocumentMetadata())
        }
        let tail = fileText[markerRange.upperBound...]
        guard let close = tail.range(of: "*/") else { return (fileText, DocumentMetadata()) }
        // Must be the very end of the file (allowing trailing whitespace).
        guard tail[close.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (fileText, DocumentMetadata())
        }
        let payload = tail[..<close.lowerBound].components(separatedBy: .whitespacesAndNewlines).joined()
        guard let data = Data(base64Encoded: payload),
              let metadata = try? JSONDecoder().decode(DocumentMetadata.self, from: data) else {
            return (fileText, DocumentMetadata())
        }
        var body = String(fileText[..<markerRange.lowerBound])
        if body.hasSuffix("\n\n") { body.removeLast(2) }
        return (body, metadata)
    }

    public static func join(body: String, metadata: DocumentMetadata) -> String {
        guard !metadata.isEmpty else { return body }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(metadata) else { return body }
        let b64 = data.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed])
        return body + "\n\n" + marker + "\n" + b64 + "\n*/\n"
    }

    /// Normalizes line endings so offsets are stable across platforms.
    public static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}
