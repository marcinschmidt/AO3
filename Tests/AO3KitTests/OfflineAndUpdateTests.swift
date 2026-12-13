import XCTest
@testable import AO3Kit

final class OfflineAndUpdateTests: XCTestCase {
    func testOfflineMerge() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("offline-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineStore(directory: directory)
        let info = WorkSummary(id: 10, title: "T", chapterCount: 3)
        try store.save(WorkDetail(info: info, chapters: [Chapter(index: 1, title: "1", html: "<p>a</p>")]))
        try store.save(WorkDetail(info: info, chapters: [Chapter(index: 3, title: "3", html: "<p>c</p>")]))
        XCTAssertEqual(store.storedChapters(workID: 10), [1, 3])
        XCTAssertEqual(store.storedWorkIDs(), [10])
        XCTAssertGreaterThan(store.totalSize(), 0)
        try store.delete(workID: 10)
        XCTAssertEqual(store.storedWorkIDs(), [])
    }

    func testUpdateChecker() async {
        var library = Library()
        library.setFollowed(true, for: WorkSummary(id: 1, title: "A", chapterCount: 2))
        library.setFollowed(true, for: WorkSummary(id: 2, title: "B", chapterCount: 5))
        library.setFollowed(true, for: WorkSummary(id: 3, title: "C", chapterCount: 1))
        let checker = UpdateChecker { id in
            switch id {
            case 1: return WorkSummary(id: 1, title: "A", chapterCount: 4)
            case 2: return WorkSummary(id: 2, title: "B", chapterCount: 5)
            default: throw AO3Error.notFound
            }
        }
        let result = await checker.check(library.allEntries)
        XCTAssertEqual(result.updates.map(\.work.id), [1])
        XCTAssertEqual(result.updates.first?.newChapters, 2)
        XCTAssertEqual(result.refreshed.count, 2)
        XCTAssertNotNil(result.failures[3])
    }

    func testUpdateCheckerStopsOnRateLimit() async {
        var library = Library()
        for id in 1...3 { library.setFollowed(true, for: WorkSummary(id: id, title: "\(id)")) }
        let checker = UpdateChecker { _ in throw AO3Error.rateLimited(retryAfter: 60) }
        let result = await checker.check(library.allEntries)
        XCTAssertEqual(result.failures.count, 1)
    }

    func testReaderDocument() {
        let chapter = Chapter(index: 2, title: "Ch <2>", html: "<p>Body</p>", notesHTML: "<p>N</p>")
        let work = WorkSummary(id: 1, title: "W", language: "Polski", chapterCount: 3, expectedChapters: nil)
        let html = ReaderDocument.html(for: chapter, of: work, style: ReaderStyle(fontSize: 24, theme: .dark),
                                       restoreFraction: 0.5)
        XCTAssertTrue(html.contains("font-size: 24.0px"))
        XCTAssertTrue(html.contains("#1c1c1e"))
        XCTAssertTrue(html.contains("Ch &lt;2&gt;"))
        XCTAssertTrue(html.contains("lang=\"pl\""))
        XCTAssertTrue(html.contains("Rozdział 2 z 3/?"))
        XCTAssertTrue(html.contains("0.5 * maxScroll()"))
    }
}
