import Foundation
import PDFKit
import Testing
@testable import SluglineKit

@Suite("Pagination & export")
struct LayoutExportTests {
    @Test func wrapping() {
        let r = Paginator.wrapRanges("The quick brown fox jumps over the lazy dog", width: 10)
        let s = "The quick brown fox jumps over the lazy dog" as NSString
        #expect(r.map { s.substring(with: $0) } == ["The quick", "brown fox", "jumps over", "the lazy", "dog"])
        #expect(r.allSatisfy { $0.length <= 10 })
        #expect(Paginator.wrapRanges("", width: 10).count == 1)
        #expect(Paginator.wrapRanges("Supercalifragilistic", width: 8).map(\.length) == [8, 8, 4])
    }

    @Test func dialogueLayout() {
        let script = FountainParser.parse("INT. ROOM - DAY\n\nBOB\n(quietly)\nHello there.")
        let pages = Paginator.paginate(script)
        #expect(pages.pageCount == 1)
        let rows = pages.pages[0].lines.filter { !$0.isBlank }
        #expect(rows.map(\.type) == [.sceneHeading, .character, .parenthetical, .dialogue])
        #expect(rows.map(\.indent) == [0, 22, 16, 10])
        // One blank between heading and cue, none inside the dialogue block.
        #expect(pages.pages[0].lines.map(\.isBlank) == [false, true, false, false, false])
    }

    func longScript(scenes: Int) -> String {
        (1...scenes).map { i in
            """
            INT. ROOM \(i) - DAY

            A long action line that describes everything happening in the room in great detail, wrapping across rows.

            MAYA
            This is a line of dialogue. It goes on for a while. It really does keep going. And going.

            """
        }.joined(separator: "\n")
    }

    @Test func multiPagePaginationRespectsLimits() {
        let script = FountainParser.parse(longScript(scenes: 40))
        let paged = Paginator.paginate(script)
        #expect(paged.pageCount > 3)
        for page in paged.pages {
            #expect(page.lines.count <= Paginator.linesPerPage)
            #expect(page.lines.first?.isBlank == false)
            // No scene heading stranded as the last row.
            #expect(page.lines.last?.type != .sceneHeading)
        }
        #expect(paged.page(forLine: 0) == 1)
    }

    @Test func longDialogueSplitsWithMoreAndContd() {
        let speech = Array(repeating: "I keep talking and talking.", count: 80).joined(separator: " ")
        let script = FountainParser.parse("INT. ROOM - DAY\n\nMAYA\n\(speech)")
        let paged = Paginator.paginate(script)
        #expect(paged.pageCount >= 2)
        #expect(paged.pages[0].lines.last?.text.string == "(MORE)")
        #expect(paged.pages[1].lines.first?.text.string == "MAYA (CONT'D)")
    }

    @Test func pageBreakForcesNewPage() {
        let paged = Paginator.paginate(FountainParser.parse("One.\n\n===\n\nTwo."))
        #expect(paged.pageCount == 2)
    }

    @Test func pdfRenders() throws {
        let text = "Title: Test\nAuthor: Me\n\n" + longScript(scenes: 10)
        let script = FountainParser.parse(text)
        let data = PDFRenderer.render(Paginator.paginate(script))
        let doc = try #require(PDFDocument(data: data))
        #expect(doc.pageCount == Paginator.paginate(script).pageCount + 1)
        let pageText = doc.page(at: 1)?.string ?? ""
        #expect(pageText.contains("INT. ROOM 1 - DAY"))
        #expect(pageText.contains("MAYA"))
    }

    @Test func fdxRoundTrip() throws {
        let text = """
        Title: Round Trip
        Author: Me

        INT. KITCHEN - NIGHT

        Maya stirs the *soup*.

        MAYA
        (quietly)
        You're late.

        CUT TO:

        THE HALLWAY

        !BANG
        """
        let original = FountainParser.parse(text)
        let fdx = FinalDraft.export(original)
        #expect(fdx.contains("<Paragraph Type=\"Scene Heading\"><Text>INT. KITCHEN - NIGHT</Text></Paragraph>"))
        #expect(fdx.contains("<Text Style=\"Italic\">soup</Text>"))
        let back = try FinalDraft.importFountain(fromFDX: Data(fdx.utf8))
        let reparsed = FountainParser.parse(back)
        let a = original.lines.filter { $0.type.isPrintable }.map { "\($0.type):\($0.displayText)" }
        let b = reparsed.lines.filter { $0.type.isPrintable }.map { "\($0.type):\($0.displayText)" }
        #expect(a == b)
        #expect(reparsed.title == "Round Trip")
    }

    @Test func fdxRejectsGarbage() {
        #expect(throws: FinalDraft.ImportError.self) {
            try FinalDraft.importFountain(fromFDX: Data("<html></html>".utf8))
        }
    }
}
