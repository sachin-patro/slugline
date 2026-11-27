import AppKit
import FoundationModels
import Observation
import SluglineKit
import SwiftUI

/// The `??` companion. It never writes the script: it offers words and short phrases
/// for the exact spot you're stuck on, plus a few questions to spark your own thinking.
@MainActor
@Observable
final class AssistController {
    enum Phase: Equatable {
        case idle, loading, ready, failed(String)
    }

    /// What the writer is asking about.
    enum Target: Equatable {
        /// Replace this range (a selection, or the word just before the caret).
        case replace(NSRange, String)
        /// Insert at the caret.
        case insert(Int)
        /// No text target — inspiration only.
        case none(Int)

        var location: Int {
            switch self {
            case let .replace(r, _): r.location
            case let .insert(l), let .none(l): l
            }
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var suggestions: [String] = []
    private(set) var sparks: [String] = []
    private(set) var target: Target = .none(0)
    private(set) var element: ElementType = .action
    private(set) var speaker: String?
    private(set) var engineName = ""
    var question = ""

    @ObservationIgnored private weak var editor: EditorController?
    @ObservationIgnored private var popover: NSPopover?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// A fresh on-device session, warmed up when the writer types the first "?".
    @ObservationIgnored private var warmSession: LanguageModelSession?

    init(editor: EditorController) {
        self.editor = editor
    }

    var headline: String {
        switch target {
        case let .replace(_, word): "Other ways to say “\(word.count > 40 ? String(word.prefix(38)) + "…" : word)”"
        case .insert: "What could go here"
        case .none: "Something to think about"
        }
    }

    var contextLabel: String {
        if let speaker, element.isDialogueBlock { return "\(element.labelText) · \(speaker)" }
        return element.labelText
    }

    /// Load the on-device model ahead of time so "??" answers quickly.
    func prewarm() {
        guard warmSession == nil, SystemLanguageModel.default.isAvailable else { return }
        let session = LanguageModelSession(instructions: Self.instructions)
        session.prewarm()
        warmSession = session
    }

    // MARK: Present / dismiss

    func present(at location: Int) {
        guard let editor else { return }
        let tv = editor.textView
        let sel = tv.selectedRange()
        let ns = editor.storage.string as NSString

        element = editor.caretElement
        speaker = speakerName(for: editor.caretLine)
        if sel.length > 0 {
            target = .replace(sel, ns.substring(with: sel))
        } else if location > 0, let scalar = UnicodeScalar(ns.character(at: location - 1)),
                  CharacterSet.letters.contains(scalar) || scalar == "'" {
            let word = tv.selectionRange(forProposedRange: NSRange(location: location - 1, length: 0), granularity: .selectByWord)
            if word.length > 0, word.location + word.length == location {
                target = .replace(word, ns.substring(with: word))
            } else {
                target = .insert(location)
            }
        } else if [.dialogue, .action, .parenthetical, .lyrics, .sceneHeading, .character].contains(element) {
            target = .insert(location)
        } else {
            target = .none(location)
        }
        question = ""
        showPopover(at: location)
        run()
    }

    private func showPopover(at location: Int) {
        guard let editor else { return }
        popover?.close()
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = NSHostingController(rootView: AssistView(assist: self))
        let tv = editor.textView
        var rect = tv.caretRect(at: location)
        if rect == .zero { rect = NSRect(x: tv.textContainerOrigin.x, y: 0, width: 1, height: 16) }
        rect.size.width = max(rect.width, 1)
        pop.show(relativeTo: rect, of: tv, preferredEdge: .maxY)
        popover = pop
    }

    func dismiss() {
        task?.cancel()
        popover?.close()
        popover = nil
        phase = .idle
        editor?.focusTextView()
    }

    /// Put back the "??" the writer typed (they meant it literally).
    func keepLiteral() {
        guard let editor else { return }
        let loc = target.location
        dismiss()
        if case let .replace(r, _) = target {
            editor.replace(NSRange(location: r.location + r.length, length: 0), with: "??",
                           select: NSRange(location: r.location + r.length + 2, length: 0))
        } else {
            editor.replace(NSRange(location: loc, length: 0), with: "??", select: NSRange(location: loc + 2, length: 0))
        }
    }

    // MARK: Choosing

    func choose(_ suggestion: String) {
        guard let editor else { return }
        let text = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dismiss()
        switch target {
        case let .replace(range, original):
            // Keep the original as an alternative: nothing is ever lost.
            let fitted = matchCase(text, to: original)
            let newRange = NSRange(location: range.location, length: (fitted as NSString).length)
            editor.undoManager?.beginUndoGrouping()
            editor.replace(range, with: fitted, select: NSRange(location: newRange.location + newRange.length, length: 0))
            editor.storage.removeAttribute(AlternativesStore.key, range: newRange)
            editor.makeAlternative(range: newRange, variants: [original, fitted], active: 1)
            editor.undoManager?.endUndoGrouping()
            editor.undoManager?.setActionName("Use Suggestion")
        case let .insert(location), let .none(location):
            let ns = editor.storage.string as NSString
            var insertion = text
            if location > 0, let prev = UnicodeScalar(ns.character(at: location - 1)),
               !CharacterSet.whitespacesAndNewlines.contains(prev), !(text.first.map { ".,!?;:—".contains($0) } ?? false) {
                insertion = " " + insertion
            }
            editor.replace(NSRange(location: location, length: 0), with: insertion,
                           select: NSRange(location: location + (insertion as NSString).length, length: 0))
        }
    }

    private func matchCase(_ suggestion: String, to original: String) -> String {
        if original == original.uppercased(), original.contains(where: \.isLetter) { return suggestion.uppercased() }
        if let first = original.first, first.isUppercase, let s = suggestion.first, s.isLowercase {
            return suggestion.prefix(1).uppercased() + suggestion.dropFirst()
        }
        return suggestion
    }

    #if DEBUG
    func debugPreview(word: String = "sad", suggestions: [String], sparks: [String]) {
        target = .replace(NSRange(location: 0, length: (word as NSString).length), word)
        element = .dialogue
        speaker = "MAYA"
        engineName = "On-device"
        self.suggestions = suggestions
        self.sparks = sparks
        phase = .ready
    }
    #endif

    // MARK: Running

    func ask() {
        run()
    }

    func run() {
        guard let editor else { return }
        task?.cancel()
        phase = .loading
        suggestions = []
        sparks = []
        let prompt = buildPrompt(editor: editor)
        let preferClaude = UserDefaults.standard.bool(forKey: Prefs.claudeForSuggestions)
        let session = warmSession
        warmSession = nil
        task = Task { [weak self] in
            do {
                let result = try await Self.generate(prompt: prompt, preferClaude: preferClaude, session: session) { name in
                    self?.engineName = name
                }
                guard !Task.isCancelled, let self else { return }
                self.suggestions = Array(result.suggestions.map(Self.clean).filter { !$0.isEmpty }.prefix(6))
                self.sparks = Array(result.sparks.map(Self.clean).filter { !$0.isEmpty }.prefix(3))
                self.phase = .ready
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    }

    private func speakerName(for line: Int) -> String? {
        guard let editor else { return nil }
        var i = line
        while i >= 0, editor.parsed.lines.indices.contains(i) {
            let l = editor.parsed.lines[i]
            if l.type == .character { return FountainParser.characterName(from: l.displayText) }
            if !l.type.isDialogueBlock { return nil }
            i -= 1
        }
        return nil
    }

    struct Prompt: Sendable {
        var task: String
        var context: String
    }

    private func buildPrompt(editor: EditorController) -> Prompt {
        let ns = editor.storage.string as NSString
        let loc = target.location
        // Context: the current scene up to a little past the caret, capped.
        let sceneStart = editor.currentScene?.range.location ?? max(0, loc - 2500)
        let before = ns.substring(with: NSRange(location: max(sceneStart, loc - 2200), length: loc - max(sceneStart, loc - 2200)))
        let afterLength = min(400, ns.length - loc)
        var after = ns.substring(with: NSRange(location: loc, length: afterLength))
        if case let .replace(r, _) = target {
            let tail = r.location + r.length
            after = ns.substring(with: NSRange(location: tail, length: min(400, ns.length - tail)))
        }
        let beforeMarked: String
        if case let .replace(r, word) = target {
            let pre = ns.substring(with: NSRange(location: max(sceneStart, r.location - 2200), length: r.location - max(sceneStart, r.location - 2200)))
            beforeMarked = pre + "⟦" + word + "⟧"
        } else {
            beforeMarked = before + "▮"
        }
        var context = ""
        if let title = editor.parsed.title { context += "Script title: \(InlineMarkup.printable(title).string)\n" }
        if !editor.parsed.characters.isEmpty { context += "Characters: \(editor.parsed.characters.prefix(12).joined(separator: ", "))\n" }
        context += "Writer is on a \(element.displayName.lowercased()) line"
        if let speaker, element.isDialogueBlock { context += " spoken by \(speaker)" }
        context += ".\n\nScene (Fountain screenplay format):\n" + beforeMarked + after

        var task: String
        switch target {
        case let .replace(_, word):
            task = "The writer is stuck on the words marked ⟦\(word)⟧. Offer 5 alternative words or short phrases that could replace exactly that span and fit this moment, voice and character. Each must be a drop-in replacement of similar length."
        case .insert:
            task = element.isDialogueBlock
                ? "The caret ▮ is where the writer paused mid-dialogue. Offer 5 single words or very short phrases (max 4 words) that could come next at the caret, in this character's voice. Don't finish the sentence for them."
                : "The caret ▮ is where the writer paused. Offer 5 single words or very short phrases (max 4 words) that could come next — vivid, specific, visual."
            if element == .sceneHeading { task = "The writer is naming a location for a scene heading. Offer 5 evocative, specific location names (max 4 words each, ALL CAPS)." }
            if element == .character { task = "The writer is naming a character. Offer 5 fitting character names (ALL CAPS, max 3 words)." }
        case .none:
            task = "The writer is between beats and wants inspiration. Offer no suggestions (empty list) — only sparks."
        }
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { task += "\nThe writer also asks: \"\(q)\". Let this guide both suggestions and sparks." }
        task += "\nAlso give 2 sparks: short questions (max 18 words) that help the writer think about what this moment needs. Sparks are never script text."
        return Prompt(task: task, context: context)
    }

    static let instructions = """
    You are a quiet writing companion inside a screenwriting app. The writer is learning the craft \
    and writes every word of their screenplay themselves. You help only in two ways: \
    (1) suggestions — options for a single word or a very short phrase at a precise spot, and \
    (2) sparks — short questions that prompt the writer's own thinking. \
    Never write lines of dialogue, action, or scenes. Never exceed 5 words in a suggestion. \
    Match the script's voice, era, tone, and the speaking character. Be specific, not generic.
    """

    struct Result: Sendable {
        var suggestions: [String]
        var sparks: [String]
    }

    static func generate(prompt: Prompt, preferClaude: Bool, session: LanguageModelSession? = nil,
                         engine: @MainActor (String) -> Void) async throws -> Result {
        let onDevice = SystemLanguageModel.default.isAvailable
        if onDevice, !(preferClaude && ClaudeClient.stored != nil) {
            engine("On-device")
            return try await generateOnDevice(prompt, session: session)
        }
        guard let client = ClaudeClient.stored else {
            throw AssistError.noEngine(OnDeviceStatus.current.explanation)
        }
        engine("Claude")
        return try await generateWithClaude(prompt, client: client)
    }

    enum AssistError: LocalizedError {
        case noEngine(String)
        var errorDescription: String? {
            switch self {
            case let .noEngine(reason): "\(reason) You can also add a Claude API key in Settings → AI."
            }
        }
    }

    private static func generateOnDevice(_ prompt: Prompt, session warm: LanguageModelSession?) async throws -> Result {
        let session = warm ?? LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt.context + "\n\n" + prompt.task, generating: AssistPayload.self)
        return Result(suggestions: response.content.suggestions, sparks: response.content.sparks)
    }

    private static func generateWithClaude(_ prompt: Prompt, client: ClaudeClient) async throws -> Result {
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "suggestions": ["type": "array", "items": ["type": "string"]],
                "sparks": ["type": "array", "items": ["type": "string"]],
            ],
            "required": ["suggestions", "sparks"],
            "additionalProperties": false,
        ]
        let data = try await client.structured(system: instructions, user: prompt.context + "\n\n" + prompt.task,
                                               schema: schema, effort: "low", maxTokens: 4000)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ClaudeClient.Failure.malformed }
        return Result(suggestions: obj["suggestions"] as? [String] ?? [], sparks: obj["sparks"] as? [String] ?? [])
    }
}

@Generable
struct AssistPayload {
    @Guide(description: "Up to 5 options: single words or very short phrases (max 5 words). No full sentences.")
    var suggestions: [String]
    @Guide(description: "Two short questions (max 18 words) that help the writer think. Never script text.")
    var sparks: [String]
}

/// Whether Apple's on-device model can run here, in plain words.
enum OnDeviceStatus {
    case available
    case unavailable(String)

    static var current: OnDeviceStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case let .unavailable(reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                return .unavailable("Apple Intelligence is turned off (System Settings → Apple Intelligence & Siri).")
            case .deviceNotEligible:
                return .unavailable("This Mac can't run Apple's on-device model.")
            case .modelNotReady:
                return .unavailable("Apple's on-device model is still downloading.")
            @unknown default:
                return .unavailable("Apple's on-device model isn't available.")
            }
        }
    }

    var isAvailable: Bool { if case .available = self { true } else { false } }

    var explanation: String {
        switch self {
        case .available: "Apple's on-device model is ready."
        case let .unavailable(reason): reason
        }
    }
}
