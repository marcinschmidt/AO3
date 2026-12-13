import Foundation
import SwiftSoup

/// Builds EPUB 3 files (with an EPUB 2 NCX for older readers) from AO3 works.
/// The output is accepted by Send to Kindle, Apple Books and KOReader.
public struct EPUBBuilder: Sendable {
    public struct Options: Sendable {
        public var includeAuthorNotes: Bool
        public var includeTitlePage: Bool
        /// Date written on the title page and in `dcterms:modified`.
        public var date: Date

        public init(includeAuthorNotes: Bool = true, includeTitlePage: Bool = true, date: Date = Date()) {
            self.includeAuthorNotes = includeAuthorNotes
            self.includeTitlePage = includeTitlePage
            self.date = date
        }
    }

    public var options: Options

    public init(options: Options = Options()) {
        self.options = options
    }

    /// Title of the book; marks partial downloads, e.g. "Title (rozdz. 3–7)".
    public static func bookTitle(for work: WorkDetail) -> String {
        let indices = work.chapters.map(\.index)
        guard let first = indices.min(), let last = indices.max() else { return work.info.title }
        return bookTitle(for: work.info, chapters: first...last)
    }

    public static func bookTitle(for info: WorkSummary, chapters range: ClosedRange<Int>) -> String {
        guard info.chapterCount > 1, !(range.lowerBound == 1 && range.upperBound >= info.chapterCount) else {
            return info.title
        }
        return range.lowerBound == range.upperBound
            ? "\(info.title) (rozdz. \(range.lowerBound))"
            : "\(info.title) (rozdz. \(range.lowerBound)–\(range.upperBound))"
    }

    /// Safe file name, e.g. "All_the_Young_Dudes_ch3-7.epub".
    public static func fileName(for work: WorkDetail) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        var base = String(work.info.title.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        while base.contains("__") { base = base.replacingOccurrences(of: "__", with: "_") }
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if base.isEmpty { base = "ao3_\(work.info.id)" }
        base = String(base.prefix(80))
        let indices = work.chapters.map(\.index)
        if let first = indices.min(), let last = indices.max(), work.info.chapterCount > 1,
           !(first == 1 && last >= work.info.chapterCount) {
            base += first == last ? "_ch\(first)" : "_ch\(first)-\(last)"
        }
        return base + ".epub"
    }

    public func build(_ work: WorkDetail) throws -> Data {
        guard !work.chapters.isEmpty else { throw AO3Error.parse("Brak rozdziałów do zapisania") }
        let info = work.info
        let title = Self.bookTitle(for: work)
        let language = Self.languageCode(info.language)
        let chapterIndices = work.chapters.map(\.index)
        let identifier = "urn:ao3:work:\(info.id):ch\(chapterIndices.min()!)-\(chapterIndices.max()!)"

        var zip = ZipWriter()
        zip.add(path: "mimetype", contents: Data("application/epub+zip".utf8))
        zip.add(path: "META-INF/container.xml", contents: Data(Self.containerXML.utf8))
        zip.add(path: "OEBPS/style.css", contents: Data(Self.stylesheet.utf8))

        var manifest: [(id: String, href: String, type: String, properties: String?)] = [
            ("nav", "nav.xhtml", "application/xhtml+xml", "nav"),
            ("ncx", "toc.ncx", "application/x-dtbncx+xml", nil),
            ("css", "style.css", "text/css", nil),
        ]
        var spine: [String] = []
        var toc: [(href: String, title: String)] = []

        if options.includeTitlePage {
            zip.add(path: "OEBPS/title.xhtml", contents: Data(titlePage(work, title: title, language: language).utf8))
            manifest.append(("title", "title.xhtml", "application/xhtml+xml", nil))
            spine.append("title")
            toc.append(("title.xhtml", "Informacje o utworze"))
        }
        for chapter in work.chapters.sorted(by: { $0.index < $1.index }) {
            let id = String(format: "chapter-%03d", chapter.index)
            let href = "\(id).xhtml"
            zip.add(path: "OEBPS/\(href)", contents: Data(try chapterPage(chapter, language: language).utf8))
            manifest.append((id, href, "application/xhtml+xml", nil))
            spine.append(id)
            toc.append((href, chapter.title))
        }

        zip.add(path: "OEBPS/nav.xhtml", contents: Data(navDocument(toc: toc, title: title, language: language).utf8))
        zip.add(path: "OEBPS/toc.ncx", contents: Data(ncx(toc: toc, title: title, identifier: identifier).utf8))
        zip.add(path: "OEBPS/content.opf", contents: Data(packageDocument(
            info: info, title: title, identifier: identifier, language: language,
            manifest: manifest, spine: spine).utf8))
        return zip.finalize()
    }

    /// Writes the EPUB into `directory` and returns its URL.
    public func write(_ work: WorkDetail, to directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(Self.fileName(for: work))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try build(work).write(to: url, options: .atomic)
        return url
    }

    // MARK: - Documents

    private func packageDocument(info: WorkSummary, title: String, identifier: String, language: String,
                                 manifest: [(id: String, href: String, type: String, properties: String?)],
                                 spine: [String]) -> String {
        let modified = Self.isoFormatter.string(from: options.date)
        let creators = (info.authors.isEmpty ? ["Anonymous"] : info.authors)
            .map { "    <dc:creator>\(xml($0))</dc:creator>" }.joined(separator: "\n")
        let subjects = (info.fandoms + info.relationships).prefix(10)
            .map { "    <dc:subject>\(xml($0))</dc:subject>" }.joined(separator: "\n")
        let items = manifest.map { item in
            let properties = item.properties.map { " properties=\"\($0)\"" } ?? ""
            return "    <item id=\"\(item.id)\" href=\"\(item.href)\" media-type=\"\(item.type)\"\(properties)/>"
        }.joined(separator: "\n")
        let itemrefs = spine.map { "    <itemref idref=\"\($0)\"/>" }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="\(language)">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="bookid">\(xml(identifier))</dc:identifier>
            <dc:title>\(xml(title))</dc:title>
        \(creators)
            <dc:language>\(language)</dc:language>
            <dc:publisher>Archive of Our Own</dc:publisher>
            <dc:source>\(xml(info.url.absoluteString))</dc:source>
            <dc:description>\(xml(info.summary))</dc:description>
        \(subjects)
            <meta property="dcterms:modified">\(modified)</meta>
          </metadata>
          <manifest>
        \(items)
          </manifest>
          <spine toc="ncx">
        \(itemrefs)
          </spine>
        </package>
        """
    }

    private func navDocument(toc: [(href: String, title: String)], title: String, language: String) -> String {
        let items = toc.map { "      <li><a href=\"\($0.href)\">\(xml($0.title))</a></li>" }.joined(separator: "\n")
        return xhtmlPage(title: title, language: language, body: """
          <nav epub:type="toc" id="toc">
            <h1>Spis treści</h1>
            <ol>
        \(items)
            </ol>
          </nav>
        """)
    }

    private func ncx(toc: [(href: String, title: String)], title: String, identifier: String) -> String {
        let points = toc.enumerated().map { offset, entry in
            """
                <navPoint id="np\(offset + 1)" playOrder="\(offset + 1)">
                  <navLabel><text>\(xml(entry.title))</text></navLabel>
                  <content src="\(entry.href)"/>
                </navPoint>
            """
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
          <head>
            <meta name="dtb:uid" content="\(xml(identifier))"/>
            <meta name="dtb:depth" content="1"/>
            <meta name="dtb:totalPageCount" content="0"/>
            <meta name="dtb:maxPageNumber" content="0"/>
          </head>
          <docTitle><text>\(xml(title))</text></docTitle>
          <navMap>
        \(points)
          </navMap>
        </ncx>
        """
    }

    private func titlePage(_ work: WorkDetail, title: String, language: String) -> String {
        let info = work.info
        func row(_ label: String, _ values: [String]) -> String {
            values.isEmpty ? "" : "<dt>\(label)</dt><dd>\(xml(values.joined(separator: ", ")))</dd>\n"
        }
        let indices = work.chapters.map(\.index)
        let included = indices.count == info.chapterCount && info.chapterCount > 0
            ? "wszystkie (\(info.chapterLabel))"
            : "\(indices.min()!)–\(indices.max()!) z \(info.chapterLabel)"
        var meta = ""
        meta += row("Autor", info.authors.isEmpty ? ["Anonymous"] : info.authors)
        meta += row("Fandom", info.fandoms)
        meta += row("Ocena", [info.rating.rawValue])
        meta += row("Ostrzeżenia", info.warnings)
        meta += row("Kategoria", info.categories)
        meta += row("Relacje", info.relationships)
        meta += row("Postacie", info.characters)
        meta += row("Tagi", info.freeforms)
        meta += row("Seria", info.series.map { "część \($0.part): \($0.name)" })
        meta += row("Język", info.language.isEmpty ? [] : [info.language])
        meta += row("Słowa", [Self.number(info.words)])
        meta += row("Rozdziały", [included])
        meta += row("Aktualizacja", info.updated.isEmpty ? [] : [info.updated])
        meta += row("Pobrano", [Self.dayFormatter.string(from: options.date)])
        let summary = info.summary.isEmpty ? "" : """
          <h2>Streszczenie</h2>
          \(info.summary.components(separatedBy: "\n\n").map { "<p>\(xml($0))</p>" }.joined(separator: "\n"))
        """
        return xhtmlPage(title: title, language: language, body: """
          <section class="titlepage" epub:type="titlepage">
            <h1>\(xml(info.title))</h1>
            <p class="byline">\(xml(info.authorLine))</p>
            <dl>
        \(meta)    </dl>
        \(summary)
            <p class="source">Źródło: <a href="\(xml(info.url.absoluteString))">\(xml(info.url.absoluteString))</a></p>
          </section>
        """)
    }

    private func chapterPage(_ chapter: Chapter, language: String) throws -> String {
        var body = "  <section epub:type=\"chapter\">\n    <h2>\(xml(chapter.title))</h2>\n"
        if options.includeAuthorNotes, let notes = chapter.notesHTML, !notes.isEmpty {
            body += "    <aside class=\"notes\"><p class=\"notes-label\">Notatki autora:</p>\(try Self.xhtmlFragment(notes))</aside>\n"
        }
        body += try Self.xhtmlFragment(chapter.html)
        if options.includeAuthorNotes, let notes = chapter.endNotesHTML, !notes.isEmpty {
            body += "\n    <aside class=\"notes\"><p class=\"notes-label\">Notatki końcowe:</p>\(try Self.xhtmlFragment(notes))</aside>"
        }
        body += "\n  </section>"
        return xhtmlPage(title: chapter.title, language: language, body: body)
    }

    private func xhtmlPage(title: String, language: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(language)" lang="\(language)">
        <head>
          <meta charset="UTF-8"/>
          <title>\(xml(title))</title>
          <link rel="stylesheet" type="text/css" href="style.css"/>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: - HTML -> XHTML

    /// Converts AO3 HTML into well-formed XHTML that e-readers accept.
    /// Remote images and embedded media are replaced by links, because
    /// Send to Kindle rejects books that reference external resources.
    static func xhtmlFragment(_ html: String) throws -> String {
        let doc = try SwiftSoup.parseBodyFragment(html)
        guard let body = doc.body() else { return "" }
        try body.select("script, style, iframe, object, embed, form, input, button").remove()
        for media in try body.select("img, audio, video").array() {
            let source = try media.attr("src")
            let label = try media.attr("alt").isEmpty ? "[\(media.tagName() == "img" ? "obraz" : "multimedia")]" : "[obraz: \(try media.attr("alt"))]"
            if source.hasPrefix("http") {
                let link = try doc.createElement("a")
                try link.attr("href", source)
                try link.text(label)
                try media.replaceWith(link)
            } else {
                try media.replaceWith(TextNode(label, nil))
            }
        }
        try normalizeLegacyMarkup(body)
        doc.outputSettings()
            .syntax(syntax: .xml)
            .escapeMode(.xhtml)
            .prettyPrint(pretty: false)
            .charset(.utf8)
        return try body.html()
    }

    /// Legacy HTML that AO3 accepts but EPUB 3 (HTML5) forbids.
    private static let renamedTags: [String: (tag: String, style: String?)] = [
        "strike": ("s", nil),
        "center": ("div", "text-align: center"),
        "font": ("span", nil),
        "big": ("span", "font-size: larger"),
        "tt": ("code", nil),
        "acronym": ("abbr", nil),
        "blink": ("span", nil),
        "marquee": ("span", nil),
    ]

    private static let globalAttributes: Set<String> = ["class", "id", "title", "lang", "dir", "style"]
    private static let elementAttributes: [String: Set<String>] = [
        "a": ["href"],
        "td": ["colspan", "rowspan"],
        "th": ["colspan", "rowspan", "scope"],
        "ol": ["start", "reversed", "type"],
        "li": ["value"],
        "blockquote": ["cite"],
        "q": ["cite"],
        "del": ["cite", "datetime"],
        "ins": ["cite", "datetime"],
        "time": ["datetime"],
        "abbr": [],
        "col": ["span"],
        "colgroup": ["span"],
    ]

    /// Renames obsolete tags, turns presentational attributes into CSS and
    /// drops attributes HTML5 does not allow, so the chapter passes epubcheck.
    static func normalizeLegacyMarkup(_ root: Element) throws {
        var seenIDs = Set<String>()
        for element in try root.select("*").array() where element !== root {
            var styles: [String] = []
            let original = element.tagName().lowercased()
            if let replacement = renamedTags[original] {
                try element.tagName(replacement.tag)
                if let style = replacement.style { styles.append(style) }
            }
            let tag = element.tagName().lowercased()
            let allowed = globalAttributes.union(elementAttributes[tag] ?? [])
            guard let attributes = element.getAttributes() else { continue }
            for attribute in attributes.asList() {
                let key = attribute.getKey()
                let lower = key.lowercased()
                let value = attribute.getValue().trimmingCharacters(in: .whitespaces)
                switch lower {
                case "align" where !value.isEmpty:
                    styles.append(tag == "img" || tag == "table" ? "float: \(value)" : "text-align: \(value)")
                case "valign" where !value.isEmpty:
                    styles.append("vertical-align: \(value)")
                case "color" where original == "font" && !value.isEmpty:
                    styles.append("color: \(value)")
                case "face" where original == "font" && !value.isEmpty:
                    styles.append("font-family: \(value)")
                case "bgcolor" where !value.isEmpty:
                    styles.append("background-color: \(value)")
                case "width" where tag == "table" || tag == "td" || tag == "th":
                    if !value.isEmpty { styles.append("width: \(value.allSatisfy(\.isNumber) ? value + "px" : value)") }
                case "name" where tag == "a" && !value.isEmpty && !element.hasAttr("id"):
                    try element.attr("id", value)
                default:
                    break
                }
                if !allowed.contains(lower) {
                    try element.removeAttr(key)
                }
            }
            // IDs must be unique and contain no whitespace.
            if element.hasAttr("id") {
                let id = try element.attr("id")
                if id.isEmpty || id.contains(where: \.isWhitespace) || !seenIDs.insert(id).inserted {
                    try element.removeAttr("id")
                }
            }
            if tag == "ol", element.hasAttr("type"),
               !["1", "a", "A", "i", "I"].contains(try element.attr("type")) {
                try element.removeAttr("type")
            }
            if !styles.isEmpty {
                let existing = try element.attr("style").trimmingCharacters(in: .whitespaces)
                let joined = (existing.isEmpty ? [] : [existing.hasSuffix(";") ? String(existing.dropLast()) : existing])
                    + styles
                try element.attr("style", joined.joined(separator: "; "))
            }
        }
    }

    // MARK: - Helpers

    static let containerXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles>
        <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
      </rootfiles>
    </container>
    """

    static let stylesheet = """
    body { font-family: serif; line-height: 1.5; margin: 0 0.5em; }
    h1, h2 { text-align: center; line-height: 1.2; }
    h2 { margin: 1.5em 0 1em; }
    p { margin: 0 0 0.8em; }
    .byline { text-align: center; font-style: italic; }
    dl { margin: 1em 0; }
    dt { font-weight: bold; margin-top: 0.4em; }
    dd { margin-left: 1em; }
    aside.notes { margin: 1em 0; padding: 0.5em 1em; border-left: 3px solid #999; font-size: 0.9em; }
    .notes-label { font-weight: bold; }
    .source { font-size: 0.8em; margin-top: 2em; }
    blockquote { margin: 1em 1.5em; }
    hr { margin: 1.5em 20%; }
    """

    static func languageCode(_ language: String) -> String {
        let map: [String: String] = [
            "English": "en", "Polski": "pl", "Deutsch": "de", "Español": "es", "Français": "fr",
            "Italiano": "it", "Русский": "ru", "Português brasileiro": "pt-BR", "Português europeu": "pt-PT",
            "日本語": "ja", "中文-普通话 國語": "zh", "한국어": "ko", "Nederlands": "nl", "Svenska": "sv",
            "Čeština": "cs", "Українська": "uk", "Türkçe": "tr", "Suomi": "fi", "Norsk": "no", "Dansk": "da",
            "Magyar": "hu", "Bahasa Indonesia": "id", "Tiếng Việt": "vi", "العربية": "ar", "עברית": "he",
        ]
        return map[language.trimmingCharacters(in: .whitespaces)] ?? "en"
    }

    static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "pl_PL")
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

/// Escapes text for XML.
func xml(_ text: String) -> String {
    var result = ""
    result.reserveCapacity(text.count)
    for scalar in text.unicodeScalars {
        switch scalar {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&apos;"
        default:
            // Drop control characters that are illegal in XML 1.0.
            if scalar.value < 0x20 && scalar != "\n" && scalar != "\t" && scalar != "\r" { continue }
            result.unicodeScalars.append(scalar)
        }
    }
    return result
}
