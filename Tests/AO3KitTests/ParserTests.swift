import XCTest
@testable import AO3Kit

final class ParserTests: XCTestCase {
    func testSearchResults() throws {
        let page = try AO3Parser.parseWorkList(html: try fixture("search"))
        XCTAssertEqual(page.totalResults, 1234)
        XCTAssertTrue(page.hasNextPage)
        XCTAssertEqual(page.works.count, 2)

        let first = page.works[0]
        XCTAssertEqual(first.id, 111)
        XCTAssertEqual(first.title, "The Lighthouse Keeper")
        XCTAssertEqual(first.authors, ["Writer", "Co"])
        XCTAssertEqual(first.fandoms, ["Original Work"])
        XCTAssertEqual(first.rating, .teen)
        XCTAssertEqual(first.categories, ["F/F", "Gen"])
        XCTAssertEqual(first.relationships, ["Anna/Beata"])
        XCTAssertEqual(first.characters, ["Anna", "Beata"])
        XCTAssertEqual(first.freeforms, ["Slow Burn", "Fluff"])
        XCTAssertEqual(first.summary, "First paragraph.\n\nSecond paragraph.")
        XCTAssertEqual(first.words, 12345)
        XCTAssertEqual(first.chapterCount, 3)
        XCTAssertNil(first.expectedChapters)
        XCTAssertFalse(first.isComplete)
        XCTAssertEqual(first.kudos, 1001)
        XCTAssertEqual(first.comments, 42)
        XCTAssertEqual(first.bookmarks, 77)
        XCTAssertEqual(first.hits, 23456)
        XCTAssertEqual(first.updated, "12 Oct 2026")
        XCTAssertFalse(first.restricted)

        let second = page.works[1]
        XCTAssertEqual(second.authors, ["Anonymous"])
        XCTAssertTrue(second.restricted)
        XCTAssertEqual(second.rating, .explicit)
        XCTAssertEqual(second.categories, [])
        XCTAssertEqual(second.fandoms, ["Fandom X", "Fandom Y"])
        XCTAssertEqual(second.language, "Polski")
        XCTAssertTrue(second.isComplete)
        XCTAssertEqual(second.series, [SeriesLink(id: 555, name: "The Saga", part: 2)])
    }

    func testMultiChapterWork() throws {
        let work = try AO3Parser.parseWork(html: try fixture("work_multi"), workID: 333)
        XCTAssertEqual(work.info.title, "Two Chapters & More")
        XCTAssertEqual(work.info.authors, ["Author"])
        XCTAssertEqual(work.info.rating, .mature)
        XCTAssertEqual(work.info.categories, ["M/M"])
        XCTAssertEqual(work.info.characters, ["C", "D"])
        XCTAssertEqual(work.info.language, "Polski")
        XCTAssertEqual(work.info.chapterCount, 2)
        XCTAssertEqual(work.info.expectedChapters, 5)
        XCTAssertEqual(work.info.words, 5000)
        XCTAssertEqual(work.info.updated, "2026-11-30")
        XCTAssertEqual(work.published, "2025-01-02")
        XCTAssertEqual(work.info.summary, "Work summary.")
        XCTAssertEqual(work.info.series, [SeriesLink(id: 777, name: "Cycle", part: 3)])

        XCTAssertEqual(work.chapters.count, 2)
        let first = work.chapters[0]
        XCTAssertEqual(first.index, 1)
        XCTAssertEqual(first.chapterID, 1001)
        XCTAssertEqual(first.title, "Chapter 1: Beginning")
        XCTAssertFalse(first.html.contains("Chapter Text"), "landmark heading should be removed")
        XCTAssertTrue(first.html.contains("struck"))
        XCTAssertEqual(first.notesHTML?.contains("Hello readers."), true)
        XCTAssertEqual(first.endNotesHTML?.contains("See you."), true)
        XCTAssertEqual(work.chapters[1].title, "Chapter 2")
        XCTAssertNil(work.chapters[1].notesHTML)
    }

    func testSingleChapterWork() throws {
        let work = try AO3Parser.parseWork(html: try fixture("work_single"), workID: 444)
        XCTAssertEqual(work.info.title, "Short One")
        XCTAssertEqual(work.info.rating, .general)
        XCTAssertTrue(work.info.isComplete)
        XCTAssertEqual(work.chapters.count, 1)
        XCTAssertEqual(work.chapters[0].html, "<p>Only text.</p>")
        XCTAssertEqual(work.chapters[0].notesHTML?.contains("A note."), true)
        XCTAssertEqual(work.chapters[0].endNotesHTML?.contains("The end note."), true)
    }

    func testChapterIndex() throws {
        let refs = try AO3Parser.parseChapterIndex(html: try fixture("navigate"))
        XCTAssertEqual(refs, [
            ChapterRef(index: 1, chapterID: 1001, title: "Beginning", date: "2025-01-02"),
            ChapterRef(index: 2, chapterID: 1002, title: "Chapter 2", date: "2026-11-30"),
        ])
    }

    func testLoginPages() throws {
        XCTAssertEqual(try AO3Parser.authenticityToken(html: try fixture("login")), "FORMTOKEN")
        XCTAssertEqual(try AO3Parser.authenticityToken(html: try fixture("work_multi")), "TOKEN123")
        XCTAssertNil(try AO3Parser.loggedInUser(html: try fixture("login")))
        XCTAssertEqual(try AO3Parser.loggedInUser(html: try fixture("logged_in")), "reader42")
    }

    func testMissingTitleThrows() {
        XCTAssertThrowsError(try AO3Parser.parseWork(html: "<html></html>", workID: 1))
    }
}
