import Foundation

/// Parameters of AO3's work search (`/works/search`).
public struct SearchQuery: Codable, Hashable, Sendable {
    public enum SortColumn: String, Codable, CaseIterable, Sendable {
        case relevance = "_score"
        case author = "authors_to_sort_on"
        case title = "title_to_sort_on"
        case created = "created_at"
        case updated = "revised_at"
        case words = "word_count"
        case hits = "hits"
        case kudos = "kudos_count"
        case comments = "comments_count"
        case bookmarks = "bookmarks_count"

        public var label: String {
            switch self {
            case .relevance: return "Trafność"
            case .author: return "Autor"
            case .title: return "Tytuł"
            case .created: return "Data publikacji"
            case .updated: return "Data aktualizacji"
            case .words: return "Liczba słów"
            case .hits: return "Wyświetlenia"
            case .kudos: return "Kudosy"
            case .comments: return "Komentarze"
            case .bookmarks: return "Zakładki"
            }
        }
    }

    public enum Completion: String, Codable, CaseIterable, Sendable {
        case any = ""
        case complete = "T"
        case inProgress = "F"

        public var label: String {
            switch self {
            case .any: return "Wszystkie"
            case .complete: return "Ukończone"
            case .inProgress: return "W trakcie"
            }
        }
    }

    public var text: String = ""
    public var title: String = ""
    public var author: String = ""
    public var fandoms: String = ""
    public var relationships: String = ""
    public var characters: String = ""
    public var additionalTags: String = ""
    /// Tags to exclude, comma separated (AO3 `excluded_tag_names`).
    public var excludedTags: String = ""
    public var rating: Rating?
    public var completion: Completion = .any
    /// AO3 language code, e.g. "en", "pl".
    public var language: String = ""
    /// Range expression understood by AO3, e.g. "<5000", ">10000", "1000-5000".
    public var words: String = ""
    public var crossovers: Bool? = nil
    public var singleChapter: Bool = false
    public var sort: SortColumn = .relevance
    public var ascending: Bool = false

    public init(text: String = "") {
        self.text = text
    }

    public var isEmpty: Bool {
        [text, title, author, fandoms, relationships, characters, additionalTags]
            .allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    public func url(page: Int = 1, baseURL: URL = AO3Client.defaultBaseURL) -> URL {
        var items: [URLQueryItem] = [URLQueryItem(name: "commit", value: "Search")]
        func add(_ name: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { items.append(URLQueryItem(name: "work_search[\(name)]", value: trimmed)) }
        }
        add("query", text)
        add("title", title)
        add("creators", author)
        add("fandom_names", fandoms)
        add("relationship_names", relationships)
        add("character_names", characters)
        add("freeform_names", additionalTags)
        add("excluded_tag_names", excludedTags)
        if let rating { add("rating_ids", String(rating.searchID)) }
        add("complete", completion.rawValue)
        add("language_id", language)
        add("word_count", words)
        if let crossovers { add("crossover", crossovers ? "T" : "F") }
        if singleChapter { add("single_chapter", "1") }
        add("sort_column", sort.rawValue)
        add("sort_direction", ascending ? "asc" : "desc")
        if page > 1 { items.append(URLQueryItem(name: "page", value: String(page))) }

        var components = URLComponents(url: baseURL.appendingPathComponent("works/search"), resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url!
    }
}

public enum AO3Tag {
    /// AO3 tag URL escaping: "/" -> "*s*", "&" -> "*a*", "." -> "*d*", "?" -> "*q*", "#" -> "*h*".
    public static func pathComponent(for tag: String) -> String {
        let replaced = tag
            .replacingOccurrences(of: "/", with: "*s*")
            .replacingOccurrences(of: "&", with: "*a*")
            .replacingOccurrences(of: ".", with: "*d*")
            .replacingOccurrences(of: "?", with: "*q*")
            .replacingOccurrences(of: "#", with: "*h*")
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return replaced.addingPercentEncoding(withAllowedCharacters: allowed) ?? replaced
    }

    public static func worksURL(for tag: String, page: Int = 1, baseURL: URL = AO3Client.defaultBaseURL) -> URL {
        var string = baseURL.absoluteString
        if string.hasSuffix("/") { string.removeLast() }
        string += "/tags/\(pathComponent(for: tag))/works"
        if page > 1 { string += "?page=\(page)" }
        return URL(string: string)!
    }
}
