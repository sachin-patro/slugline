import AppKit
import SluglineKit
import SwiftUI

/// Plain-language explanations of each screenplay element, shown when you click the
/// element label in the margin. Learning the format happens where you write.
struct ElementGuide {
    let what: String
    let howTo: String
    let tip: String

    static func guide(for type: ElementType) -> ElementGuide {
        switch type {
        case .sceneHeading:
            ElementGuide(
                what: "Also called a slugline. It tells the reader where and when a scene happens: inside (INT.) or outside (EXT.), the place, and the time of day.",
                howTo: "Start a line with “int.” or “ext.” after a blank line — Slugline capitalizes it. Type “ - ” to get time-of-day suggestions. Press Tab on an empty line to cycle to a heading.",
                tip: "Every time the location or time changes, you need a new scene heading. Keep places consistent (“MAYA’S KITCHEN” every time) so the reader — and the outline — can track them."
            )
        case .action, .empty:
            ElementGuide(
                what: "Action (or “description”) is what we see and hear, written in the present tense.",
                howTo: "Just type. Press Return to start a new paragraph. Shift-Return breaks a line without starting a new element.",
                tip: "Write only what a camera could capture. Keep paragraphs to 1–3 lines — white space makes a script read fast. Capitalize a character’s name the first time they appear."
            )
        case .character:
            ElementGuide(
                what: "The character cue: the name of who’s speaking, centered above their dialogue.",
                howTo: "On an empty line, press Tab (or just type the name in capitals). Known names autocomplete — press Tab or Return to accept. Type “(” after the name for V.O. or O.S.",
                tip: "Use the same name every time. (V.O.) is voice-over from somewhere else; (O.S.) is off-screen but in the scene."
            )
        case .dialogue:
            ElementGuide(
                what: "What the character says, set in a narrow column under their name.",
                howTo: "After a character cue, Return lands you here. Press Return when they’re done — you’ll be back in action. Press Tab for a parenthetical.",
                tip: "People rarely say exactly what they mean. Let subtext do the work, and read it out loud — if it’s hard to say, it’s hard to act."
            )
        case .parenthetical:
            ElementGuide(
                what: "A short direction inside dialogue: how a line is said, or a small action mid-speech.",
                howTo: "Press Tab on a dialogue line, or type “(” on an empty dialogue line.",
                tip: "Use sparingly. Actors and directors dislike being told how to read a line — if the words carry the meaning, cut the parenthetical."
            )
        case .transition:
            ElementGuide(
                what: "An editing instruction between scenes, right-aligned: CUT TO:, DISSOLVE TO:, FADE OUT.",
                howTo: "Press Tab to cycle to a transition, or type a capitalized line ending in “TO:”.",
                tip: "Modern scripts use very few — a cut is assumed. Save them for moments where the transition itself means something."
            )
        case .centered:
            ElementGuide(what: "Centered text, like THE END or a title card.", howTo: "Wrap it in > and <.", tip: "Rarely needed — use for titles and the final line.")
        case .lyrics:
            ElementGuide(what: "Sung lyrics, set in italics.", howTo: "Start the line with ~.", tip: "Keep lyrics in the dialogue column under the singer’s cue.")
        case .section:
            ElementGuide(
                what: "An outline marker (not printed). Use # for acts, ## for sequences.",
                howTo: "Start a line with #. Sections show up in the outline and organize the cards.",
                tip: "Try sketching your acts as sections before writing scenes — it’s a map you can rearrange."
            )
        case .synopsis:
            ElementGuide(
                what: "A one-line summary of a scene (not printed). It appears on the scene’s index card.",
                howTo: "Start a line with = directly under a scene heading, or type on the card itself.",
                tip: "Write what changes in the scene, not what happens: “Maya realizes Leo lied” beats “Maya and Leo talk.”"
            )
        case .note:
            ElementGuide(what: "A private note to yourself (not printed).", howTo: "Wrap text in [[double brackets]].", tip: "Leave notes instead of stopping to fix things — keep moving forward in a first draft.")
        case .boneyard:
            ElementGuide(what: "Omitted text (not printed), kept for later.", howTo: "Wrap text in /* and */.", tip: "Cut boldly; the boneyard means nothing is lost.")
        case .pageBreak:
            ElementGuide(what: "Forces a new page.", howTo: "Type === on its own line.", tip: "Rarely needed — pagination is automatic.")
        case .titlePage:
            ElementGuide(
                what: "The title page: Title, Credit, Author, Draft date, Contact.",
                howTo: "At the very top of the script, write lines like “Title: My Film”. End with a blank line.",
                tip: "Keep it simple. Readers want the title, your name, and how to reach you."
            )
        }
    }
}

struct ElementGuideView: View {
    let type: ElementType

    var body: some View {
        let guide = ElementGuide.guide(for: type)
        VStack(alignment: .leading, spacing: 10) {
            Text(type.labelText)
                .font(.system(size: 15, weight: .semibold))
            Text(guide.what)
                .fixedSize(horizontal: false, vertical: true)
            section("In Slugline", guide.howTo, symbol: "keyboard")
            section("Craft tip", guide.tip, symbol: "lightbulb")
        }
        .font(.system(size: 12))
        .padding(16)
        .frame(width: 320)
    }

    private func section(_ title: String, _ body: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension EditorController {
    func showElementGuide(relativeTo rect: NSRect, of view: NSView) {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(rootView: ElementGuideView(type: caretElement))
        pop.show(relativeTo: rect, of: view, preferredEdge: .minX)
    }
}
