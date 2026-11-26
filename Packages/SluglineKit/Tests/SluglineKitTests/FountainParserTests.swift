import Foundation
import Testing
@testable import SluglineKit

@Suite("Fountain parser")
struct FountainParserTests {
    func types(_ text: String, cursorLine: Int? = nil) -> [ElementType] {
        FountainParser.parse(text, cursorLine: cursorLine).lines.map(\.type)
    }

    @Test func basicScene() {
        let text = """
        INT. KITCHEN - NIGHT

        Rain hammers the window. MAYA (30s) stirs a pot.

        MAYA
        (without looking up)
        You're late.

        CUT TO:
        """
        #expect(types(text) == [
            .sceneHeading, .empty, .action, .empty,
            .character, .parenthetical, .dialogue, .empty,
            .transition,
        ])
    }

    @Test func lineCountMatchesTextStorageParagraphs() {
        #expect(FountainParser.parse("").lines.count == 1)
        #expect(FountainParser.parse("A\n").lines.count == 2)
        #expect(FountainParser.parse("A\nB").lines.count == 2)
        let parsed = FountainParser.parse("A\n\nB")
        #expect(parsed.lines.map(\.range) == [NSRange(location: 0, length: 1), NSRange(location: 2, length: 0), NSRange(location: 3, length: 1)])
    }

    @Test func sceneHeadingVariants() {
        for heading in ["INT. HOUSE - DAY", "EXT. ROAD", "int. lowercase - day", "INT./EXT. CAR - MOVING", "I/E VAN", "EST. CITY"] {
            #expect(types(heading).first == .sceneHeading, "\(heading)")
        }
        for notHeading in ["INTERIOR DECORATING", "EXTRA EXTRA", "Interesting."] {
            #expect(types(notHeading).first != .sceneHeading, "\(notHeading)")
        }
    }

    @Test func headingNeedsBlankLineBefore() {
        #expect(types("Some action.\nINT. HOUSE - DAY") == [.action, .action])
    }

    @Test func forcedElements() {
        let parsed = FountainParser.parse(".FLASHBACK\n\n!SCREAMING IN CAPS\n\n@McCLANE\nYippee.\n\n> FADE TO:\n\n> THE END <")
        let t = parsed.lines.map(\.type)
        #expect(t == [.sceneHeading, .empty, .action, .empty, .character, .dialogue, .empty, .transition, .empty, .centered])
        #expect(parsed.lines[0].displayText == "FLASHBACK")
        #expect(parsed.lines[2].displayText == "SCREAMING IN CAPS")
        #expect(parsed.lines[4].displayText == "McCLANE")
        #expect(parsed.lines[9].displayText == "THE END")
    }

    @Test func capsLineWithoutDialogueIsAction() {
        #expect(types("Something happens.\n\nBANG!\n\nThe door flies open.") == [.action, .empty, .action, .empty, .action])
    }

    @Test func capsLineBeingTypedIsCharacter() {
        // The writer just typed "BOB" and pressed Return: caret is on the empty line below.
        #expect(types("Action.\n\nBOB\n", cursorLine: 3) == [.action, .empty, .character, .dialogue])
        // While typing the caps line itself it stays action (no flicker; Return decides).
        #expect(types("Action.\n\nBOB", cursorLine: 2) == [.action, .empty, .action])
    }

    @Test func characterExtensionsAndDual() {
        let parsed = FountainParser.parse("BOB (V.O.)\nHello.\n\nALICE ^\nHi.")
        #expect(parsed.lines[0].type == .character)
        #expect(FountainParser.characterName(from: parsed.lines[0].displayText) == "BOB")
        #expect(parsed.lines[3].isDualDialogue)
        #expect(parsed.lines[3].displayText == "ALICE")
        #expect(parsed.characters == ["BOB", "ALICE"])
    }

    @Test func characterIntroductionInActionIsNotACue() {
        #expect(types("MAYA (30s) enters the kitchen.\nShe stops.") == [.action, .action])
        #expect(types("MAYA (V.O.)\nHello.") == [.character, .dialogue])
    }

    @Test func twoSpaceLineContinuesDialogue() {
        #expect(types("BOB\nLine one.\n  \nLine two.") == [.character, .dialogue, .dialogue, .dialogue])
    }

    @Test func sectionsSynopsesNotesBoneyard() {
        let text = "# Act One\n\n= Maya meets the stranger.\n\n[[remember the rain]]\n\n/* cut this\nscene */\n\n===\n\n~ La la la"
        #expect(types(text) == [.section, .empty, .synopsis, .empty, .note, .empty, .boneyard, .boneyard, .empty, .pageBreak, .empty, .lyrics])
    }

    @Test func titlePage() {
        let text = "Title: The Long Rain\nCredit: Written by\nAuthor: Sachin\nDraft date: Nov 2026\n\nINT. HOUSE - DAY"
        let parsed = FountainParser.parse(text)
        #expect(parsed.title == "The Long Rain")
        #expect(parsed.titlePage.count == 4)
        #expect(parsed.lines[5].type == .sceneHeading)
    }

    @Test func scenesHaveExtentsCastAndPreview() {
        let text = """
        INT. KITCHEN - NIGHT
        = Maya confronts Leo.

        Rain.

        MAYA
        Late.

        LEO
        Sorry.

        EXT. STREET - DAY

        Sun.
        """
        let parsed = FountainParser.parse(text)
        #expect(parsed.scenes.count == 2)
        let first = parsed.scenes[0]
        #expect(first.heading == "INT. KITCHEN - NIGHT")
        #expect(first.synopses == ["Maya confronts Leo."])
        #expect(first.preview == "Rain.")
        #expect(first.characters == ["MAYA", "LEO"])
        let ns = text as NSString
        #expect(ns.substring(with: first.range).hasPrefix("INT. KITCHEN"))
        #expect(ns.substring(with: first.range).hasSuffix("Sorry.\n\n"))
        #expect(parsed.scenes[1].range.location + parsed.scenes[1].range.length == ns.length)
        #expect(parsed.locations == ["KITCHEN", "STREET"])
        #expect(parsed.timesOfDay.prefix(2) == ["NIGHT", "DAY"])
    }

    @Test func sceneNumbers() {
        let parsed = FountainParser.parse("INT. HOUSE - DAY #12A#")
        #expect(parsed.lines[0].sceneNumber == "12A")
        #expect(parsed.lines[0].displayText == "INT. HOUSE - DAY")
    }

    @Test func lineIndexLookup() {
        let parsed = FountainParser.parse("ab\ncd\n\nef")
        #expect(parsed.lineIndex(containing: 0) == 0)
        #expect(parsed.lineIndex(containing: 2) == 0) // end of line 0
        #expect(parsed.lineIndex(containing: 3) == 1)
        #expect(parsed.lineIndex(containing: 6) == 2)
        #expect(parsed.lineIndex(containing: 9) == 3)
    }

    @Test func headingSplit() {
        #expect(FountainParser.splitHeading("INT. KITCHEN - NIGHT") == ("KITCHEN", "NIGHT"))
        #expect(FountainParser.splitHeading("EXT. ROOF") == ("ROOF", nil))
        #expect(FountainParser.splitHeading("INT./EXT. CAR - DRIVING - DAY") == ("CAR - DRIVING", "DAY"))
    }
}

@Suite("Inline markup")
struct InlineMarkupTests {
    @Test func emphasis() {
        let result = InlineMarkup.printable("He is *very* **angry** and _sad_ ***now***")
        #expect(result.string == "He is very angry and sad now")
        let ns = result.string as NSString
        #expect(result.styles[ns.range(of: "very").location] == .italic)
        #expect(result.styles[ns.range(of: "angry").location] == .bold)
        #expect(result.styles[ns.range(of: "sad").location] == .underline)
        #expect(result.styles[ns.range(of: "now").location] == [.bold, .italic])
        #expect(result.styles[0] == [])
    }

    @Test func unpairedAndEscaped() {
        #expect(InlineMarkup.printable("5 * 3 = 15").string == "5 * 3 = 15")
        #expect(InlineMarkup.printable("a \\*literal\\* star").string == "a *literal* star")
    }

    @Test func notesAreStripped() {
        #expect(InlineMarkup.printable("She leaves. [[make this sadder]]").string == "She leaves.")
        #expect(InlineMarkup.printable("Keep /* not this */ this").string == "Keep  this")
    }
}

@Suite("Metadata codec")
struct MetadataCodecTests {
    @Test func roundTrip() {
        let body = "INT. HOUSE - DAY\n\nMaya waits.\n"
        let meta = DocumentMetadata(alternatives: [
            AlternativeRecord(location: 18, length: 4, variants: ["Maya", "Leo */ tricky"], activeIndex: 0),
        ])
        let file = MetadataCodec.join(body: body, metadata: meta)
        #expect(file.hasPrefix(body))
        let (b, m) = MetadataCodec.split(file)
        #expect(b == body)
        #expect(m == meta)
        // The trailer is a boneyard, so parsers ignore it.
        let parsed = FountainParser.parse(file)
        #expect(parsed.lines.filter { $0.type == .boneyard }.count >= 2)
    }

    @Test func noMetadataIsUntouched() {
        let body = "Just a script /* with boneyard */\n"
        #expect(MetadataCodec.join(body: body, metadata: DocumentMetadata()) == body)
        #expect(MetadataCodec.split(body).body == body)
    }
}
