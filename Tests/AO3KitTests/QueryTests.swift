import XCTest
@testable import AO3Kit

final class QueryTests: XCTestCase {
    func testSearchURL() {
        var query = SearchQuery(text: "coffee shop")
        query.fandoms = "Original Work"
        query.rating = .teen
        query.completion = .complete
        query.words = ">1000"
        query.excludedTags = "Angst"
        query.sort = .kudos
        let url = query.url(page: 3)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        XCTAssertEqual(url.path, "/works/search")
        XCTAssertEqual(value("work_search[query]"), "coffee shop")
        XCTAssertEqual(value("work_search[fandom_names]"), "Original Work")
        XCTAssertEqual(value("work_search[rating_ids]"), "11")
        XCTAssertEqual(value("work_search[complete]"), "T")
        XCTAssertEqual(value("work_search[word_count]"), ">1000")
        XCTAssertEqual(value("work_search[excluded_tag_names]"), "Angst")
        XCTAssertEqual(value("work_search[sort_column]"), "kudos_count")
        XCTAssertEqual(value("page"), "3")
        XCTAssertNil(value("work_search[title]"), "empty fields are omitted")
    }

    func testTagURL() {
        XCTAssertEqual(AO3Tag.pathComponent(for: "Sirius Black/Remus Lupin"), "Sirius%20Black*s*Remus%20Lupin")
        XCTAssertEqual(AO3Tag.pathComponent(for: "Harry Potter - J. K. Rowling"), "Harry%20Potter%20-%20J*d*%20K*d*%20Rowling")
        XCTAssertEqual(AO3Tag.pathComponent(for: "A & B"), "A%20*a*%20B")
        XCTAssertEqual(AO3Tag.worksURL(for: "Fluff", page: 2).absoluteString,
                       "https://archiveofourown.org/tags/Fluff/works?page=2")
    }

    func testFormEncoding() {
        XCTAssertEqual(AO3Client.formEncode([("user[login]", "zażółć"), ("p", "a b&c=d")]),
                       "user%5Blogin%5D=za%C5%BC%C3%B3%C5%82%C4%87&p=a+b%26c%3Dd")
    }
}
