import Combine
import SluglineKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let fountain = UTType(exportedAs: "app.slugline.fountain", conformingTo: .plainText)
    nonisolated static let finalDraft = UTType(importedAs: "com.finaldraft.fdx", conformingTo: .xml)
}

/// Supplies the live script when SwiftUI asks the document for a snapshot to save.
@MainActor
protocol ScriptContentSource: AnyObject {
    func currentContent() -> (body: String, metadata: DocumentMetadata)
}

/// A screenplay on disk: Fountain text, plus Slugline extras tucked in a boneyard trailer.
///
/// The live text is owned by the editor (an `NSTextStorage`); this object only holds what
/// was loaded and asks the editor for the current content at save time.
nonisolated final class ScreenplayDocument: ReferenceFileDocument, @unchecked Sendable {
    static var readableContentTypes: [UTType] { [.fountain, .finalDraft, .plainText] }
    static var writableContentTypes: [UTType] { [.fountain] }

    let initialBody: String
    let initialMetadata: DocumentMetadata
    /// Set by the editor on the main actor.
    weak var source: (any ScriptContentSource)?

    init(body: String = "", metadata: DocumentMetadata = DocumentMetadata()) {
        initialBody = body
        initialMetadata = metadata
    }

    required init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if configuration.contentType.conforms(to: .finalDraft) || configuration.file.filename?.lowercased().hasSuffix(".fdx") == true {
            initialBody = try FinalDraft.importFountain(fromFDX: data)
            initialMetadata = DocumentMetadata()
        } else {
            let text = String(decoding: data, as: UTF8.self)
            let (body, metadata) = MetadataCodec.split(MetadataCodec.normalize(text))
            initialBody = body
            initialMetadata = metadata
        }
    }

    struct Snapshot: Sendable {
        var body: String
        var metadata: DocumentMetadata
    }

    /// The latest content, published by the editor after every change. Saving reads this
    /// from whatever thread it's on — it must never wait for the main thread, which may
    /// itself be waiting for the save (that deadlock was the beach ball on app switch).
    private let lock = NSLock()
    private var published: Snapshot?

    func publish(body: String, metadata: DocumentMetadata) {
        lock.withLock { published = Snapshot(body: body, metadata: metadata) }
    }

    func snapshot(contentType: UTType) throws -> Snapshot {
        if Thread.isMainThread {
            // On the main thread we can read the live editor directly (freshest possible).
            let live: Snapshot? = MainActor.assumeIsolated {
                self.source.map { source in
                    let content = source.currentContent()
                    return Snapshot(body: content.body, metadata: content.metadata)
                }
            }
            if let live { return live }
        }
        return lock.withLock { published } ?? Snapshot(body: initialBody, metadata: initialMetadata)
    }

    func fileWrapper(snapshot: Snapshot, configuration: WriteConfiguration) throws -> FileWrapper {
        let text = MetadataCodec.join(body: snapshot.body, metadata: snapshot.metadata)
        return FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
