import XCTest
@testable import AO3Kit

final class EPUBTests: XCTestCase {
    func sampleWork() throws -> WorkDetail {
        try AO3Parser.parseWork(html: try fixture("work_multi"), workID: 333)
    }

    func testTitlesAndFileNames() throws {
        var work = try sampleWork()
        // 2 of 2 published chapters -> whole work
        XCTAssertEqual(EPUBBuilder.bookTitle(for: work), "Two Chapters & More")
        XCTAssertEqual(EPUBBuilder.fileName(for: work), "Two_Chapters_More.epub")
        work.chapters = work.chapters(in: 2...2)
        XCTAssertEqual(EPUBBuilder.bookTitle(for: work), "Two Chapters & More (rozdz. 2)")
        XCTAssertEqual(EPUBBuilder.fileName(for: work), "Two_Chapters_More_ch2.epub")
    }

    func testZipLayout() throws {
        let data = try EPUBBuilder().build(try sampleWork())
        // First entry must be the uncompressed "mimetype" file.
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4b, 0x03, 0x04])
        XCTAssertEqual(data[8], 0, "mimetype must be stored")
        let name = String(decoding: data[30..<38], as: UTF8.self)
        XCTAssertEqual(name, "mimetype")
        let mime = String(decoding: data[38..<58], as: UTF8.self)
        XCTAssertEqual(mime, "application/epub+zip")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("OEBPS/chapter-001.xhtml"))
        XCTAssertTrue(text.contains("OEBPS/chapter-002.xhtml"))
        XCTAssertTrue(text.contains("<dc:language>pl</dc:language>"))
        XCTAssertTrue(text.contains("Two Chapters &amp; More"))
    }

    func testXHTMLNormalisation() throws {
        let html = try EPUBBuilder.xhtmlFragment("""
        <p align="center" onclick="x()">A&nbsp;<strike>b</strike><br></p><center>c</center>
        <font color="red" size="3">d</font><img src="https://e.com/i.png" alt="pic">
        <a name="n1">x</a><a name="n1">y</a><table border="1" cellpadding="2"><tr><td valign="top">t</td></tr></table>
        """)
        XCTAssertTrue(html.contains("<p style=\"text-align: center\">"))
        XCTAssertFalse(html.contains("onclick"))
        XCTAssertTrue(html.contains("<s>b</s>"))
        XCTAssertTrue(html.contains("<br />") || html.contains("<br/>"))
        XCTAssertTrue(html.contains("<div style=\"text-align: center\">c</div>"))
        XCTAssertTrue(html.contains("<span style=\"color: red\">d</span>"))
        XCTAssertTrue(html.contains("<a href=\"https://e.com/i.png\">[obraz: pic]</a>"))
        XCTAssertFalse(html.contains("<img"))
        XCTAssertEqual(html.components(separatedBy: "id=\"n1\"").count, 2, "duplicate ids removed")
        XCTAssertFalse(html.contains("cellpadding"))
        XCTAssertTrue(html.contains("vertical-align: top"))
        XCTAssertFalse(html.contains("&nbsp;"), "named entities are not valid XML")
    }

    func testCRC32() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926)
    }
}
