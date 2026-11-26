import Foundation

/// Every kind of line a screenplay can contain.
///
/// Slugline stores scripts as [Fountain](https://fountain.io) plain text; these are the
/// Fountain element types, plus a few structural ones (`empty`, `titlePage`).
public enum ElementType: String, Codable, Sendable, CaseIterable {
    case empty
    case sceneHeading
    case action
    case character
    case parenthetical
    case dialogue
    case transition
    case centered
    case lyrics
    case section
    case synopsis
    case note
    case boneyard
    case pageBreak
    case titlePage

    public var displayName: String {
        switch self {
        case .empty: "Empty"
        case .sceneHeading: "Scene Heading"
        case .action: "Action"
        case .character: "Character"
        case .parenthetical: "Parenthetical"
        case .dialogue: "Dialogue"
        case .transition: "Transition"
        case .centered: "Centered"
        case .lyrics: "Lyrics"
        case .section: "Section"
        case .synopsis: "Synopsis"
        case .note: "Note"
        case .boneyard: "Omitted"
        case .pageBreak: "Page Break"
        case .titlePage: "Title Page"
        }
    }

    /// Elements that print on the page (as opposed to writer-only structure and notes).
    public var isPrintable: Bool {
        switch self {
        case .sceneHeading, .action, .character, .parenthetical, .dialogue, .transition, .centered, .lyrics:
            true
        default:
            false
        }
    }

    /// Elements that are part of a dialogue block (character cue and what follows it).
    public var isDialogueBlock: Bool {
        self == .character || self == .parenthetical || self == .dialogue
    }
}
