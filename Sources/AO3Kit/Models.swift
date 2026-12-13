import Foundation

/// AO3 content rating.
public enum Rating: String, Codable, CaseIterable, Sendable {
    case notRated = "Not Rated"
    case general = "General Audiences"
    case teen = "Teen And Up Audiences"
    case mature = "Mature"
    case explicit = "Explicit"

    /// Identifier used by the AO3 search form (`work_search[rating_ids]`).
    public var searchID: Int {
        switch self {
        case .notRated: return 9
        case .general: return 10
        case .teen: return 11
        case .mature: return 12
        case .explicit: return 13
        }
    }

    /// Short label shown in the app.
    public var shortLabel: String {
        switch self {
        case .notRated: return "?"
        case .general: return "G"
        case .teen: return "T"
        case .mature: return "M"
        case .explicit: return "E"
        }
    }

    public init(label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self = Rating.allCases.first { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }
            ?? Rating.allCases.first { trimmed.localizedCaseInsensitiveContains($0.rawValue) }
            ?? .notRated
    }
}

/// Metadata of a work, as shown in search results or at the top of a work page.
public struct WorkSummary: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var authors: [String]
    public var fandoms: [String]
    public var rating: Rating
    public var warnings: [String]
    public var categories: [String]
    public var relationships: [String]
    public var characters: [String]
    public var freeforms: [String]
    public var summary: String
    public var language: String
    public var words: Int
    /// Number of chapters published so far.
    public var chapterCount: Int
    /// Planned number of chapters, `nil` when the author wrote "?".
    public var expectedChapters: Int?
    public var kudos: Int
    public var hits: Int
    public var comments: Int
    public var bookmarks: Int
    /// Date of the last update as written by AO3 (yyyy-MM-dd or "12 Jan 2020").
    public var updated: String
    /// Work is visible to logged-in AO3 users only.
    public var restricted: Bool
    /// "Part 2 of Series Name" entries.
    public var series: [SeriesLink]

    public init(
        id: Int, title: String, authors: [String] = [], fandoms: [String] = [],
        rating: Rating = .notRated, warnings: [String] = [], categories: [String] = [],
        relationships: [String] = [], characters: [String] = [], freeforms: [String] = [],
        summary: String = "", language: String = "", words: Int = 0, chapterCount: Int = 1,
        expectedChapters: Int? = 1, kudos: Int = 0, hits: Int = 0, comments: Int = 0,
        bookmarks: Int = 0, updated: String = "", restricted: Bool = false, series: [SeriesLink] = []
    ) {
        self.id = id
        self.title = title
        self.authors = authors
        self.fandoms = fandoms
        self.rating = rating
        self.warnings = warnings
        self.categories = categories
        self.relationships = relationships
        self.characters = characters
        self.freeforms = freeforms
        self.summary = summary
        self.language = language
        self.words = words
        self.chapterCount = chapterCount
        self.expectedChapters = expectedChapters
        self.kudos = kudos
        self.hits = hits
        self.comments = comments
        self.bookmarks = bookmarks
        self.updated = updated
        self.restricted = restricted
        self.series = series
    }

    public var isComplete: Bool {
        if let expected = expectedChapters { return chapterCount >= expected }
        return false
    }

    public var url: URL { URL(string: "https://archiveofourown.org/works/\(id)")! }

    public var authorLine: String { authors.isEmpty ? "Anonymous" : authors.joined(separator: ", ") }

    /// "3/?" or "12/12".
    public var chapterLabel: String { "\(chapterCount)/\(expectedChapters.map(String.init) ?? "?")" }

    /// Every tag of the work, used by local tag filters.
    public var allTags: [String] {
        fandoms + warnings + categories + relationships + characters + freeforms
    }
}

public struct SeriesLink: Codable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var part: Int

    public init(id: Int, name: String, part: Int) {
        self.id = id
        self.name = name
        self.part = part
    }
}

/// A chapter of a work with its text.
public struct Chapter: Codable, Hashable, Identifiable, Sendable {
    /// 1-based position in the work.
    public var index: Int
    /// AO3 chapter id; `nil` for single-chapter works.
    public var chapterID: Int?
    public var title: String
    /// Chapter text as HTML (inner HTML of AO3's `userstuff` block).
    public var html: String
    public var notesHTML: String?
    public var endNotesHTML: String?

    public var id: Int { index }

    public init(index: Int, chapterID: Int? = nil, title: String, html: String,
                notesHTML: String? = nil, endNotesHTML: String? = nil) {
        self.index = index
        self.chapterID = chapterID
        self.title = title
        self.html = html
        self.notesHTML = notesHTML
        self.endNotesHTML = endNotesHTML
    }
}

/// Entry of a work's chapter index (`/works/ID/navigate`).
public struct ChapterRef: Codable, Hashable, Sendable {
    public var index: Int
    public var chapterID: Int
    public var title: String
    public var date: String

    public init(index: Int, chapterID: Int, title: String, date: String) {
        self.index = index
        self.chapterID = chapterID
        self.title = title
        self.date = date
    }
}

/// A work with (some of) its chapters.
public struct WorkDetail: Codable, Hashable, Sendable {
    public var info: WorkSummary
    public var published: String
    public var chapters: [Chapter]

    public init(info: WorkSummary, published: String = "", chapters: [Chapter]) {
        self.info = info
        self.published = published
        self.chapters = chapters
    }

    /// Chapters whose index falls in `range` (1-based, inclusive).
    public func chapters(in range: ClosedRange<Int>) -> [Chapter] {
        chapters.filter { range.contains($0.index) }
    }
}

/// One page of search or tag listing results.
public struct SearchPage: Sendable {
    public var works: [WorkSummary]
    public var page: Int
    public var totalResults: Int?
    public var hasNextPage: Bool

    public init(works: [WorkSummary], page: Int, totalResults: Int?, hasNextPage: Bool) {
        self.works = works
        self.page = page
        self.totalResults = totalResults
        self.hasNextPage = hasNextPage
    }
}
