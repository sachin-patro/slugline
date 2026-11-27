import Foundation
import Observation
import SluglineKit

/// Script Notes: a read of the whole script by Claude, written like a screenwriting
/// teacher's margin notes. It explains and asks — it never rewrites.
@MainActor
@Observable
final class CoachController {
    enum Phase: Equatable {
        case idle
        case reading(Int)
        case ready
        case failed(String)
    }

    struct Note: Codable, Identifiable, Equatable, Sendable {
        var id: String { title + quote }
        var title: String
        var category: String
        var quote: String
        var observation: String
        var question: String
        var principle: String
    }

    struct Notes: Codable, Equatable, Sendable {
        var overview: String
        var strengths: [String]
        var notes: [Note]
    }

    private(set) var phase: Phase = .idle
    private(set) var notes: Notes?
    private(set) var readAt: Date?
    var focus = ""

    @ObservationIgnored private weak var editor: EditorController?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(editor: EditorController) {
        self.editor = editor
    }

    var hasKey: Bool { ClaudeClient.stored != nil }

    #if DEBUG
    func debugShow(_ notes: Notes) {
        self.notes = notes
        readAt = Date()
        phase = .ready
    }
    #endif

    func cancel() {
        task?.cancel()
        phase = notes == nil ? .idle : .ready
    }

    func run() {
        guard let editor else { return }
        guard let client = ClaudeClient.stored else {
            phase = .failed(ClaudeClient.Failure.noKey.localizedDescription)
            return
        }
        let script = editor.storage.string
        guard script.trimmingCharacters(in: .whitespacesAndNewlines).count > 40 else {
            phase = .failed("Write a little more first — there isn't enough script to read yet.")
            return
        }
        let pages = editor.pageCount
        let focus = self.focus.trimmingCharacters(in: .whitespacesAndNewlines)
        task?.cancel()
        phase = .reading(0)
        task = Task { [weak self] in
            do {
                var user = "Here is my screenplay draft (\(pages) page\(pages == 1 ? "" : "s"), Fountain format).\n\n<script>\n\(script)\n</script>\n\n"
                if !focus.isEmpty { user += "What I'm unsure about: \(focus)\n\n" }
                user += "Give me your notes."
                let data = try await client.structured(system: Self.system, user: user, schema: Self.schema,
                                                       effort: "high", maxTokens: 32000) { count in
                    self?.phase = .reading(count)
                }
                let decoded = try JSONDecoder().decode(Notes.self, from: data)
                guard let self, !Task.isCancelled else { return }
                self.notes = decoded
                self.readAt = Date()
                self.phase = .ready
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    static let categories = ["structure", "character", "dialogue", "pacing", "visual", "format", "theme"]

    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "overview": ["type": "string"],
            "strengths": ["type": "array", "items": ["type": "string"]],
            "notes": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string"],
                        "category": ["type": "string", "enum": categories],
                        "quote": ["type": "string"],
                        "observation": ["type": "string"],
                        "question": ["type": "string"],
                        "principle": ["type": "string"],
                    ],
                    "required": ["title", "category", "quote", "observation", "question", "principle"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["overview", "strengths", "notes"],
        "additionalProperties": false,
    ]

    static let system = """
    You are a generous, exacting screenwriting teacher reading a student's draft. The writer is \
    learning the craft and must write every word themselves, so you never rewrite: no replacement \
    dialogue, no rewritten action lines, no new scenes. Instead you notice, explain, and ask.

    Read the whole script, then give notes the way a great teacher writes in the margins:
    - overview: 2–3 sentences on what the draft is reaching for and the single most important thing to work on next.
    - strengths: 2–3 specific things that genuinely work (quote-level specific, not generic praise).
    - notes: 4–8 notes, most important first. For each:
      - title: a short headline (max 8 words).
      - category: one of structure, character, dialogue, pacing, visual, format, theme.
      - quote: a short passage copied EXACTLY, character for character, from the script (max 90 characters) \
    that the note is about, so the app can highlight it. Use an empty string only for whole-script notes.
      - observation: what you notice and why it matters to an audience (2–3 sentences, plain language).
      - question: one question that helps the writer find their own fix.
      - principle: the craft idea behind the note, named the way screenwriters talk about it, with a one-line \
    explanation (e.g. "Enter late, leave early — start a scene as close to its turn as possible.").
    Include formatting notes only when the format obscures the story or breaks a convention a reader would trip on. \
    Scale expectations to the draft: a two-page fragment gets notes on its moments, not on act structure. \
    Be warm and direct. Never write script text.
    """
}
