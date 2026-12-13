import Foundation
import Observation
import SwiftUI
import AO3Kit

/// App-wide state: AO3 client, local library, offline copies and settings.
@MainActor
@Observable
final class AppModel {
    let client = AO3Client()
    let offline: OfflineStore
    private let store: LibraryStore

    private(set) var library: Library
    private(set) var downloadedWorks: [WorkSummary] = []

    // Settings (persisted in UserDefaults)
    var readerStyle: ReaderStyle { didSet { saveSettings() } }
    var kindleEmail: String { didSet { saveSettings() } }
    var includeAuthorNotes: Bool { didSet { saveSettings() } }
    var hideReadInSearch: Bool { didSet { saveSettings() } }
    /// Keep every opened work on the device for offline reading.
    var cacheOpenedWorks: Bool { didSet { saveSettings() } }

    // Optional AO3 login
    private(set) var loggedInUser: String?

    // Update checks
    private(set) var isCheckingUpdates = false
    private(set) var lastUpdateCheck: Date?
    private(set) var lastUpdateFailures: [Int: String] = [:]

    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private enum Keys {
        static let readerStyle = "readerStyle"
        static let kindleEmail = "kindleEmail"
        static let includeAuthorNotes = "includeAuthorNotes"
        static let hideReadInSearch = "hideReadInSearch"
        static let cacheOpenedWorks = "cacheOpenedWorks"
        static let username = "ao3Username"
        static let lastUpdateCheck = "lastUpdateCheck"
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AO3Reader", isDirectory: true)
        store = LibraryStore(url: support.appendingPathComponent("library.json"))
        offline = OfflineStore(directory: support.appendingPathComponent("Offline", isDirectory: true))
        library = (try? store.load()) ?? Library()

        let defaults = UserDefaults.standard
        readerStyle = defaults.data(forKey: Keys.readerStyle)
            .flatMap { try? JSONDecoder().decode(ReaderStyle.self, from: $0) } ?? ReaderStyle()
        kindleEmail = defaults.string(forKey: Keys.kindleEmail) ?? ""
        includeAuthorNotes = defaults.object(forKey: Keys.includeAuthorNotes) as? Bool ?? true
        hideReadInSearch = defaults.bool(forKey: Keys.hideReadInSearch)
        cacheOpenedWorks = defaults.object(forKey: Keys.cacheOpenedWorks) as? Bool ?? true
        loggedInUser = defaults.string(forKey: Keys.username)
        lastUpdateCheck = defaults.object(forKey: Keys.lastUpdateCheck) as? Date
        refreshDownloaded()
    }

    // MARK: - Library

    /// Changes the library and saves it shortly afterwards.
    func update(_ change: (inout Library) -> Void) {
        change(&library)
        scheduleSave()
    }

    func entry(for workID: Int) -> LibraryEntry? { library[workID] }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [store] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            let snapshot = self.library
            try? store.save(snapshot)
        }
    }

    /// Saves immediately (e.g. when the app goes to the background).
    func saveNow() {
        saveTask?.cancel()
        try? store.save(library)
    }

    private func saveSettings() {
        let defaults = UserDefaults.standard
        defaults.set(try? JSONEncoder().encode(readerStyle), forKey: Keys.readerStyle)
        defaults.set(kindleEmail, forKey: Keys.kindleEmail)
        defaults.set(includeAuthorNotes, forKey: Keys.includeAuthorNotes)
        defaults.set(hideReadInSearch, forKey: Keys.hideReadInSearch)
        defaults.set(cacheOpenedWorks, forKey: Keys.cacheOpenedWorks)
    }

    // MARK: - AO3 access

    func search(_ query: SearchQuery, page: Int) async throws -> SearchPage {
        try await client.search(query, page: page)
    }

    func works(tagged tag: String, page: Int) async throws -> SearchPage {
        try await client.works(tagged: tag, page: page)
    }

    /// Fresh metadata of a work; also refreshes the library entry.
    func refreshInfo(workID: Int) async throws -> WorkSummary {
        let info = try await withRelogin { try await self.client.workInfo(id: workID) }
        if library[workID] != nil { update { $0.applyCheck(info) } }
        return info
    }

    /// Downloads the whole work from AO3 (one request).
    @discardableResult
    func fetchWork(id: Int, cache: Bool) async throws -> WorkDetail {
        let detail = try await withRelogin { try await self.client.work(id: id, fullWork: true) }
        if library[id] != nil { update { $0.applyCheck(detail.info) } }
        if cache {
            let merged = try offline.save(detail)
            refreshDownloaded()
            return merged
        }
        return detail
    }

    /// Work for the reader: the offline copy when there is one, AO3 otherwise.
    func readableWork(id: Int, preferOffline: Bool = true) async throws -> WorkDetail {
        if preferOffline, let stored = try? offline.load(workID: id), !stored.chapters.isEmpty {
            return stored
        }
        return try await fetchWork(id: id, cache: cacheOpenedWorks)
    }

    /// Saves only the chosen chapters for offline reading.
    func downloadOffline(workID: Int, chapters range: ClosedRange<Int>) async throws -> Int {
        var detail = try await fetchWork(id: workID, cache: false)
        detail.chapters = detail.chapters(in: range)
        try offline.save(detail)
        refreshDownloaded()
        return detail.chapters.count
    }

    func deleteOffline(workID: Int) {
        try? offline.delete(workID: workID)
        refreshDownloaded()
    }

    func deleteAllOffline() {
        for id in offline.storedWorkIDs() { try? offline.delete(workID: id) }
        refreshDownloaded()
    }

    func refreshDownloaded() {
        downloadedWorks = offline.storedWorkIDs().compactMap { id in
            library[id]?.work ?? (try? offline.load(workID: id))?.info
        }
    }

    /// Builds an EPUB of `range`, using offline chapters when they cover the range.
    func makeEPUB(workID: Int, chapters range: ClosedRange<Int>) async throws -> URL {
        var detail: WorkDetail
        if let stored = try? offline.load(workID: workID),
           Set(stored.chapters.map(\.index)).isSuperset(of: Set(range)) {
            detail = stored
        } else {
            detail = try await fetchWork(id: workID, cache: cacheOpenedWorks)
        }
        detail.chapters = detail.chapters(in: range)
        guard !detail.chapters.isEmpty else {
            throw AO3Error.parse("Brak rozdziałów w wybranym zakresie")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("EPUB", isDirectory: true)
        let builder = EPUBBuilder(options: .init(includeAuthorNotes: includeAuthorNotes))
        return try builder.write(detail, to: directory)
    }

    // MARK: - Updates of followed works

    func checkForUpdates(notify: Bool) async {
        guard !isCheckingUpdates, !library.followed.isEmpty else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        let result = await UpdateChecker(client: client).check(library.followed)
        update { library in
            for work in result.refreshed { library.applyCheck(work) }
        }
        saveNow()
        lastUpdateFailures = result.failures
        lastUpdateCheck = Date()
        UserDefaults.standard.set(lastUpdateCheck, forKey: Keys.lastUpdateCheck)
        if notify { await Notifications.post(result.updates) }
        await Notifications.setBadge(library.totalNewChapters)
    }

    func setFollowed(_ followed: Bool, work: WorkSummary) {
        update { $0.setFollowed(followed, for: work) }
        if followed { Task { await Notifications.requestAuthorization() } }
    }

    // MARK: - Optional login

    func login(username: String, password: String, remember: Bool) async throws {
        let user = try await client.login(username: username, password: password)
        loggedInUser = user
        UserDefaults.standard.set(user, forKey: Keys.username)
        if remember {
            Keychain.save(password: password, account: username)
        } else {
            Keychain.delete(account: username)
        }
    }

    func logout() async {
        await client.logout()
        if let user = loggedInUser { Keychain.delete(account: user) }
        loggedInUser = nil
        UserDefaults.standard.removeObject(forKey: Keys.username)
    }

    /// Runs `operation`; when AO3 reports a restricted work and a password is
    /// stored, logs in again (the session cookie may have expired) and retries once.
    private func withRelogin<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch AO3Error.restricted {
            guard let user = loggedInUser, let password = Keychain.password(account: user) else {
                throw AO3Error.restricted
            }
            _ = try await client.login(username: user, password: password)
            return try await operation()
        }
    }
}
