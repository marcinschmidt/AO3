import XCTest
@testable import AO3Kit

final class LibraryTests: XCTestCase {
    func work(_ id: Int, chapters: Int = 3, expected: Int? = nil, tags: [String] = []) -> WorkSummary {
        WorkSummary(id: id, title: "W\(id)", freeforms: tags, chapterCount: chapters, expectedChapters: expected)
    }

    func testStatusAndCleanup() {
        var library = Library()
        let w = work(1)
        library.setStatus(.toRead, for: w)
        XCTAssertEqual(library[1]?.status, .toRead)
        library.setStatus(nil, for: w)
        XCTAssertNil(library[1], "empty entries are dropped")

        library.markRead(w)
        XCTAssertEqual(library[1]?.status, .read)
        XCTAssertEqual(library[1]?.progress, ReadingProgress(chapter: 3, fraction: 1))
    }

    func testReadingProgressAndHistory() {
        var library = Library()
        let w = work(2, chapters: 2, expected: 2)
        library.recordReading(w, chapter: 1, fraction: 0.5)
        XCTAssertEqual(library[2]?.status, .reading)
        library.recordReading(w, chapter: 1, fraction: 0.7)
        XCTAssertEqual(library.history.count, 1, "same chapter does not duplicate history")
        library.recordReading(w, chapter: 2, fraction: 0.99)
        XCTAssertEqual(library[2]?.status, .read, "finishing the last chapter of a complete work marks it read")
        XCTAssertEqual(library.history.map(\.chapter), [2, 1])
    }

    func testUnfinishedWorkIsNotAutoMarkedRead() {
        var library = Library()
        let w = work(3, chapters: 2, expected: nil)
        library.recordReading(w, chapter: 2, fraction: 1)
        XCTAssertEqual(library[3]?.status, .reading)
    }

    func testFollowAndUpdates() {
        var library = Library()
        library.setFollowed(true, for: work(4, chapters: 3))
        XCTAssertEqual(library.applyCheck(work(4, chapters: 5)), 2)
        XCTAssertEqual(library.totalNewChapters, 2)
        XCTAssertEqual(library.followed.first?.newChapterCount, 2)
        library.acknowledgeUpdates(workID: 4)
        XCTAssertEqual(library.totalNewChapters, 0)
    }

    func testReadWorkReopensWhenUpdated() {
        var library = Library()
        library.markRead(work(5, chapters: 3))
        library.setFollowed(true, for: work(5, chapters: 3))
        library.applyCheck(work(5, chapters: 4))
        library.acknowledgeUpdates(workID: 5)
        XCTAssertEqual(library[5]?.status, .reading)
    }

    func testFilters() {
        var library = Library()
        library.hiddenTags = ["major character death"]
        let hidden = work(6, tags: ["Major Character Death"])
        let read = work(7)
        let normal = work(8)
        library.markRead(read)
        XCTAssertEqual(library.filter([hidden, read, normal], hideRead: true).map(\.id), [8])
        XCTAssertEqual(library.filter([hidden, read, normal], hideRead: false).map(\.id), [7, 8])
    }

    func testShelvesAndPersistence() throws {
        var library = Library()
        library.toggleShelf("Ulubione", for: work(9))
        library.setNote("świetne", for: work(9))
        library.markSentToKindle(workID: 9, through: 2)
        XCTAssertEqual(library.shelves, ["Ulubione"])

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lib-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LibraryStore(url: url)
        try store.save(library)
        let loaded = try store.load()
        XCTAssertEqual(loaded[9]?.note, "świetne")
        XCTAssertEqual(loaded[9]?.shelves, ["Ulubione"])
        XCTAssertEqual(loaded[9]?.sentToKindleThrough, 2)
    }
}
