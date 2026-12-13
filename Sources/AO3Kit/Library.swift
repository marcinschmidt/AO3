import Foundation

public enum ReadingStatus: String, Codable, CaseIterable, Sendable {
    case toRead
    case reading
    case read
    case dropped

    public var label: String {
        switch self {
        case .toRead: return "Do przeczytania"
        case .reading: return "Czytam"
        case .read: return "Przeczytane"
        case .dropped: return "Porzucone"
        }
    }
}

public struct ReadingProgress: Codable, Hashable, Sendable {
    /// 1-based chapter index.
    public var chapter: Int
    /// Scroll position inside the chapter, 0...1.
    public var fraction: Double

    public init(chapter: Int, fraction: Double = 0) {
        self.chapter = chapter
        self.fraction = min(max(fraction, 0), 1)
    }
}

/// What the app knows about one work: kept locally, no AO3 account needed.
public struct LibraryEntry: Codable, Hashable, Identifiable, Sendable {
    public var work: WorkSummary
    public var status: ReadingStatus?
    public var shelves: Set<String>
    public var note: String
    public var progress: ReadingProgress?
    public var addedAt: Date
    public var lastOpenedAt: Date?
    /// Followed works are checked for new chapters.
    public var isFollowed: Bool
    /// Chapters the user has already been told about.
    public var knownChapterCount: Int
    /// Highest chapter sent to Kindle so far.
    public var sentToKindleThrough: Int?

    public var id: Int { work.id }

    /// Chapters published since the user last acknowledged the work.
    public var newChapterCount: Int { max(0, work.chapterCount - knownChapterCount) }

    public init(work: WorkSummary, addedAt: Date = Date()) {
        self.work = work
        self.status = nil
        self.shelves = []
        self.note = ""
        self.progress = nil
        self.addedAt = addedAt
        self.lastOpenedAt = nil
        self.isFollowed = false
        self.knownChapterCount = work.chapterCount
        self.sentToKindleThrough = nil
    }
}

public struct HistoryItem: Codable, Hashable, Sendable {
    public var workID: Int
    public var title: String
    public var chapter: Int
    public var date: Date

    public init(workID: Int, title: String, chapter: Int, date: Date) {
        self.workID = workID
        self.title = title
        self.chapter = chapter
        self.date = date
    }
}

/// Local replacement for AO3's account features: history, "mark for later",
/// read state, bookmarks/shelves, subscriptions and tag filters.
public struct Library: Codable, Sendable {
    public private(set) var entries: [Int: LibraryEntry] = [:]
    public private(set) var history: [HistoryItem] = []
    /// Works carrying any of these tags are hidden from results (case-insensitive).
    public var hiddenTags: Set<String> = []
    public var historyLimit = 500

    public init() {}

    public subscript(workID: Int) -> LibraryEntry? { entries[workID] }

    public var allEntries: [LibraryEntry] {
        entries.values.sorted { ($0.lastOpenedAt ?? $0.addedAt) > ($1.lastOpenedAt ?? $1.addedAt) }
    }

    public func entries(with status: ReadingStatus) -> [LibraryEntry] {
        allEntries.filter { $0.status == status }
    }

    public func entries(onShelf shelf: String) -> [LibraryEntry] {
        allEntries.filter { $0.shelves.contains(shelf) }
    }

    public var shelves: [String] {
        Array(Set(entries.values.flatMap(\.shelves))).sorted()
    }

    public var followed: [LibraryEntry] {
        entries.values.filter(\.isFollowed).sorted { $0.newChapterCount != $1.newChapterCount
            ? $0.newChapterCount > $1.newChapterCount
            : $0.work.title.localizedCaseInsensitiveCompare($1.work.title) == .orderedAscending }
    }

    public var totalNewChapters: Int { entries.values.filter(\.isFollowed).map(\.newChapterCount).reduce(0, +) }

    // MARK: - Updating

    /// Adds the work or refreshes its stored metadata (keeping the user's data).
    @discardableResult
    public mutating func upsert(_ work: WorkSummary, now: Date = Date()) -> LibraryEntry {
        if var entry = entries[work.id] {
            entry.work = work
            entries[work.id] = entry
            return entry
        }
        let entry = LibraryEntry(work: work, addedAt: now)
        entries[work.id] = entry
        return entry
    }

    public mutating func setStatus(_ status: ReadingStatus?, for work: WorkSummary) {
        upsert(work)
        entries[work.id]?.status = status
        if status == .read {
            entries[work.id]?.progress = ReadingProgress(chapter: work.chapterCount, fraction: 1)
            entries[work.id]?.knownChapterCount = work.chapterCount
        }
        removeIfEmpty(work.id)
    }

    public mutating func markRead(_ work: WorkSummary) { setStatus(.read, for: work) }

    public mutating func toggleShelf(_ shelf: String, for work: WorkSummary) {
        upsert(work)
        if entries[work.id]?.shelves.contains(shelf) == true {
            entries[work.id]?.shelves.remove(shelf)
        } else {
            entries[work.id]?.shelves.insert(shelf)
        }
        removeIfEmpty(work.id)
    }

    public mutating func setNote(_ note: String, for work: WorkSummary) {
        upsert(work)
        entries[work.id]?.note = note
        removeIfEmpty(work.id)
    }

    public mutating func setFollowed(_ followed: Bool, for work: WorkSummary) {
        upsert(work)
        entries[work.id]?.isFollowed = followed
        if followed { entries[work.id]?.knownChapterCount = work.chapterCount }
        removeIfEmpty(work.id)
    }

    /// Records that a chapter was opened: updates progress, status and history.
    public mutating func recordReading(_ work: WorkSummary, chapter: Int, fraction: Double, now: Date = Date()) {
        upsert(work, now: now)
        entries[work.id]?.progress = ReadingProgress(chapter: chapter, fraction: fraction)
        entries[work.id]?.lastOpenedAt = now
        let isLastChapter = chapter >= work.chapterCount
        if isLastChapter && fraction >= 0.98 && work.isComplete {
            entries[work.id]?.status = .read
        } else if entries[work.id]?.status == nil || entries[work.id]?.status == .toRead {
            entries[work.id]?.status = .reading
        }
        if chapter > (entries[work.id]?.knownChapterCount ?? 0) {
            entries[work.id]?.knownChapterCount = min(chapter, work.chapterCount)
        }
        if let last = history.first, last.workID == work.id, last.chapter == chapter {
            history[0].date = now
        } else {
            history.insert(HistoryItem(workID: work.id, title: work.title, chapter: chapter, date: now), at: 0)
            if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        }
    }

    /// Applies fresh metadata from an update check. Returns the number of new chapters.
    @discardableResult
    public mutating func applyCheck(_ work: WorkSummary) -> Int {
        guard entries[work.id] != nil else { return 0 }
        entries[work.id]?.work = work
        return entries[work.id]?.newChapterCount ?? 0
    }

    /// The user has seen the new chapters.
    public mutating func acknowledgeUpdates(workID: Int) {
        guard let entry = entries[workID] else { return }
        entries[workID]?.knownChapterCount = entry.work.chapterCount
        if entry.status == .read && entry.work.chapterCount > (entry.progress?.chapter ?? 0) {
            entries[workID]?.status = .reading
        }
    }

    public mutating func markSentToKindle(workID: Int, through chapter: Int) {
        let previous = entries[workID]?.sentToKindleThrough ?? 0
        entries[workID]?.sentToKindleThrough = max(chapter, previous)
    }

    public mutating func remove(workID: Int) {
        entries[workID] = nil
    }

    public mutating func clearHistory() {
        history.removeAll()
    }

    private mutating func removeIfEmpty(_ id: Int) {
        guard let entry = entries[id] else { return }
        if entry.status == nil, entry.shelves.isEmpty, entry.note.isEmpty, !entry.isFollowed,
           entry.progress == nil {
            entries[id] = nil
        }
    }

    // MARK: - Filters

    public func isHidden(_ work: WorkSummary) -> Bool {
        guard !hiddenTags.isEmpty else { return false }
        let lowered = Set(hiddenTags.map { $0.lowercased() })
        return work.allTags.contains { lowered.contains($0.lowercased()) }
    }

    /// Applies the local tag filter and, optionally, hides works already read.
    public func filter(_ works: [WorkSummary], hideRead: Bool) -> [WorkSummary] {
        works.filter { work in
            if isHidden(work) { return false }
            if hideRead, entries[work.id]?.status == .read { return false }
            return true
        }
    }
}

/// Persists the library as JSON.
public struct LibraryStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() throws -> Library {
        guard FileManager.default.fileExists(atPath: url.path) else { return Library() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Library.self, from: Data(contentsOf: url))
    }

    public func save(_ library: Library) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(library).write(to: url, options: .atomic)
    }
}
