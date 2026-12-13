import Foundation
import SwiftSoup

/// Turns AO3 HTML pages into model values.
///
/// AO3 has no public API; these selectors follow the markup of the
/// public pages (search results, work pages, chapter index, login form).
public enum AO3Parser {

    // MARK: - Search results and tag listings

    public static func parseWorkList(html: String, page: Int = 1) throws -> SearchPage {
        let doc = try SwiftSoup.parse(html)
        var works: [WorkSummary] = []
        for blurb in try doc.select("li.work.blurb, li[role=article][id^=work_]").array() {
            if let work = try parseBlurb(blurb) { works.append(work) }
        }
        // De-duplicate (both selectors can match the same element).
        var seen = Set<Int>()
        works = works.filter { seen.insert($0.id).inserted }

        var total: Int?
        for heading in try doc.select("h2.heading, h3.heading").array() {
            let text = try heading.text()
            if let match = text.range(of: #"of\s+([\d,]+)\s+Works?"#, options: .regularExpression) {
                total = int(String(text[match]))
                break
            }
            if let match = text.range(of: #"^\s*([\d,]+)\s+Works?\s+found"#, options: .regularExpression) {
                total = int(String(text[match]))
                break
            }
        }
        let hasNext = !(try doc.select("ol.pagination li.next a[rel=next], ol.pagination a[rel=next]").isEmpty())
        return SearchPage(works: works, page: page, totalResults: total, hasNextPage: hasNext)
    }

    static func parseBlurb(_ blurb: Element) throws -> WorkSummary? {
        let idAttr = try blurb.attr("id")
        var workID = Int(idAttr.replacingOccurrences(of: "work_", with: ""))
        let heading = try blurb.select("div.header h4.heading").first()
        var title = ""
        if let heading {
            for link in try heading.select("a").array() where try link.attr("rel") != "author" {
                let href = try link.attr("href")
                if let id = workIDFromPath(href) {
                    title = try link.text()
                    workID = workID ?? id
                    break
                }
            }
        }
        guard let id = workID else { return nil }

        var authors = try blurb.select("div.header h4.heading a[rel=author]").array().map { try $0.text() }
        if authors.isEmpty, let heading, try heading.text().contains("Anonymous") { authors = ["Anonymous"] }
        let restricted = !(try blurb.select("div.header h4.heading img[title=Restricted]").isEmpty())

        let fandoms = try texts(blurb, "div.header h5.fandoms a.tag")
        let ratingTitle = try blurb.select("ul.required-tags span.rating").first()?.attr("title") ?? ""
        let categoryTitle = try blurb.select("ul.required-tags span.category").first()?.attr("title") ?? ""
        let updated = try blurb.select("div.header p.datetime").first()?.text() ?? ""

        var summary = WorkSummary(id: id, title: title)
        summary.authors = authors
        summary.restricted = restricted
        summary.fandoms = fandoms
        summary.rating = Rating(label: ratingTitle)
        summary.warnings = try texts(blurb, "ul.tags li.warnings a.tag")
        summary.categories = categoryTitle.isEmpty || categoryTitle == "No category"
            ? [] : categoryTitle.components(separatedBy: ", ")
        summary.relationships = try texts(blurb, "ul.tags li.relationships a.tag")
        summary.characters = try texts(blurb, "ul.tags li.characters a.tag")
        summary.freeforms = try texts(blurb, "ul.tags li.freeforms a.tag")
        summary.summary = try blurb.select("blockquote.summary").first().map(plainText) ?? ""
        summary.updated = updated
        summary.series = try blurb.select("ul.series li").array().compactMap { li in
            guard let link = try li.select("a[href^=/series/]").first(),
                  let seriesID = Int(try link.attr("href").components(separatedBy: "/").last ?? "") else { return nil }
            let part = int(try li.select("strong").first()?.text() ?? "") ?? 0
            return SeriesLink(id: seriesID, name: try link.text(), part: part)
        }
        try applyStats(try blurb.select("dl.stats").first(), to: &summary)
        return summary
    }

    // MARK: - Work page

    /// Parses `/works/ID` (optionally with `view_full_work=true`).
    public static func parseWork(html: String, workID: Int) throws -> WorkDetail {
        let doc = try SwiftSoup.parse(html)
        guard let titleElement = try doc.select("h2.title.heading").first() else {
            throw AO3Error.parse("Nie znaleziono tytułu utworu \(workID)")
        }
        var info = WorkSummary(id: workID, title: try titleElement.text())
        info.restricted = !(try titleElement.select("img[title=Restricted]").isEmpty())
        let byline = try doc.select("h3.byline.heading").first()
        info.authors = try byline?.select("a[rel=author]").array().map { try $0.text() } ?? []
        if info.authors.isEmpty, let byline { info.authors = [try byline.text()] }

        let meta = try doc.select("dl.work.meta").first()
        if let meta {
            info.rating = Rating(label: try texts(meta, "dd.rating a.tag").first ?? "")
            info.warnings = try texts(meta, "dd.warning a.tag")
            info.categories = try texts(meta, "dd.category a.tag")
            info.fandoms = try texts(meta, "dd.fandom a.tag")
            info.relationships = try texts(meta, "dd.relationship a.tag")
            info.characters = try texts(meta, "dd.character a.tag")
            info.freeforms = try texts(meta, "dd.freeform a.tag")
            info.language = try meta.select("dd.language").first()?.text() ?? ""
            info.series = try meta.select("dd.series span.position").array().compactMap { position in
                guard let link = try position.select("a[href^=/series/]").first(),
                      let id = Int(try link.attr("href").components(separatedBy: "/").last ?? "") else { return nil }
                let partText = try position.text()
                let part = partText.range(of: #"Part\s+\d+"#, options: .regularExpression)
                    .flatMap { int(String(partText[$0])) } ?? 0
                return SeriesLink(id: id, name: try link.text(), part: part)
            }
        }
        let stats = try doc.select("dl.work.meta dl.stats, dl.stats").first()
        try applyStats(stats, to: &info)
        let published = try stats?.select("dd.published").first()?.text() ?? ""
        info.updated = try stats?.select("dd.status").first()?.text() ?? published

        let preface = try doc.select("#workskin > div.preface").first()
        if let quote = try (preface ?? doc).select("div.summary blockquote.userstuff").first() {
            info.summary = try plainText(quote)
        }

        let chapters = try parseChapters(doc: doc, workID: workID)
        return WorkDetail(info: info, published: published, chapters: chapters)
    }

    static func parseChapters(doc: Document, workID: Int) throws -> [Chapter] {
        guard let container = try doc.select("#chapters").first() else { return [] }
        let chapterDivs = try container.select("> div.chapter").array()
        if chapterDivs.isEmpty {
            // Single-chapter work: the text sits directly in #chapters.
            guard let text = try container.select("div.userstuff").first() else { return [] }
            let notes = try doc.select("#workskin > div.preface div.notes blockquote.userstuff").first()
            let endNotes = try doc.select("#work_endnotes blockquote.userstuff, div.end.notes blockquote.userstuff").first()
            return [Chapter(index: 1, chapterID: nil, title: try doc.select("h2.title.heading").text(),
                            html: try cleanedHTML(text),
                            notesHTML: try notes.map { try $0.html() },
                            endNotesHTML: try endNotes.map { try $0.html() })]
        }
        var chapters: [Chapter] = []
        for (offset, div) in chapterDivs.enumerated() {
            let index = Int(try div.attr("id").replacingOccurrences(of: "chapter-", with: "")) ?? offset + 1
            let titleHeading = try div.select("div.chapter.preface h3.title").first()
            var title = try titleHeading?.text() ?? "Chapter \(index)"
            title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let chapterID = try titleHeading?.select("a").first().flatMap { link -> Int? in
                let parts = try link.attr("href").components(separatedBy: "/chapters/")
                return parts.count == 2 ? Int(parts[1].prefix { $0.isNumber }) : nil
            }
            guard let text = try div.select("div.userstuff").first() else { continue }
            let notes = try div.select("div.chapter.preface div.notes blockquote.userstuff").first()
            let endNotes = try div.select("div.end.notes blockquote.userstuff").first()
            chapters.append(Chapter(index: index, chapterID: chapterID, title: title,
                                    html: try cleanedHTML(text),
                                    notesHTML: try notes.map { try $0.html() },
                                    endNotesHTML: try endNotes.map { try $0.html() }))
        }
        return chapters
    }

    /// Inner HTML of a chapter text block without AO3's hidden "Chapter Text" landmark.
    static func cleanedHTML(_ element: Element) throws -> String {
        let copy = element.copy() as! Element
        try copy.select("h3.landmark, script").remove()
        return try copy.html().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Chapter index

    /// Parses `/works/ID/navigate`.
    public static func parseChapterIndex(html: String) throws -> [ChapterRef] {
        let doc = try SwiftSoup.parse(html)
        var refs: [ChapterRef] = []
        for (offset, li) in try doc.select("ol.chapter.index li").array().enumerated() {
            guard let link = try li.select("a").first() else { continue }
            let href = try link.attr("href")
            guard let idPart = href.components(separatedBy: "/chapters/").last,
                  let chapterID = Int(idPart.prefix { $0.isNumber }) else { continue }
            var title = try link.text()
            if let dot = title.range(of: #"^\d+\.\s*"#, options: .regularExpression) {
                title.removeSubrange(dot)
            }
            let date = try li.select("span.datetime").text()
                .trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            refs.append(ChapterRef(index: offset + 1, chapterID: chapterID, title: title, date: date))
        }
        return refs
    }

    // MARK: - Login

    /// CSRF token from any AO3 page that contains a login form.
    public static func authenticityToken(html: String) throws -> String? {
        let doc = try SwiftSoup.parse(html)
        if let meta = try doc.select("meta[name=csrf-token]").first() {
            let value = try meta.attr("content")
            if !value.isEmpty { return value }
        }
        return try doc.select("input[name=authenticity_token]").first()?.attr("value")
    }

    /// Name of the logged-in user, or `nil` for anonymous pages.
    public static func loggedInUser(html: String) throws -> String? {
        let doc = try SwiftSoup.parse(html)
        guard let greeting = try doc.select("#greeting").first() else { return nil }
        for link in try greeting.select("a[href^=/users/]").array() {
            let parts = try link.attr("href").split(separator: "/")
            if parts.count >= 2, parts[0] == "users", parts[1] != "login", parts[1] != "logout" {
                return String(parts[1])
            }
        }
        return nil
    }

    // MARK: - Helpers

    static func applyStats(_ stats: Element?, to work: inout WorkSummary) throws {
        guard let stats else { return }
        work.language = try stats.select("dd.language").first()?.text() ?? work.language
        work.words = int(try stats.select("dd.words").text()) ?? 0
        work.kudos = int(try stats.select("dd.kudos").text()) ?? 0
        work.hits = int(try stats.select("dd.hits").text()) ?? 0
        work.comments = int(try stats.select("dd.comments").text()) ?? 0
        work.bookmarks = int(try stats.select("dd.bookmarks").text()) ?? 0
        let chapters = try stats.select("dd.chapters").text()
        let parts = chapters.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        if let first = parts.first, let count = int(first) { work.chapterCount = count }
        if parts.count == 2 { work.expectedChapters = int(parts[1]) }
    }

    static func texts(_ element: Element, _ selector: String) throws -> [String] {
        try element.select(selector).array().map { try $0.text() }
    }

    /// Paragraph-preserving plain text.
    static func plainText(_ element: Element) throws -> String {
        let paragraphs = try element.select("p").array()
        if paragraphs.isEmpty { return try element.text() }
        return try paragraphs.map { try $0.text() }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// First integer in a string, ignoring thousands separators: "1,234" -> 1234.
    static func int(_ text: String) -> Int? {
        guard let range = text.range(of: #"\d[\d,]*"#, options: .regularExpression) else { return nil }
        return Int(text[range].replacingOccurrences(of: ",", with: ""))
    }

    public static func workIDFromPath(_ path: String) -> Int? {
        guard let range = path.range(of: #"/works/(\d+)"#, options: .regularExpression) else { return nil }
        return int(String(path[range]))
    }
}
