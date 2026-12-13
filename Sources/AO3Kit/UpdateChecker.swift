import Foundation

public struct WorkUpdate: Hashable, Sendable {
    public var work: WorkSummary
    public var previousChapterCount: Int
    public var newChapters: Int { work.chapterCount - previousChapterCount }
}

public struct UpdateCheckResult: Sendable {
    public var updates: [WorkUpdate] = []
    /// Fresh metadata of every checked work.
    public var refreshed: [WorkSummary] = []
    public var failures: [Int: String] = [:]
}

/// Checks followed works for new chapters (replacement for AO3 subscriptions).
public struct UpdateChecker: Sendable {
    public typealias Fetch = @Sendable (Int) async throws -> WorkSummary

    private let fetch: Fetch

    public init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    public init(client: AO3Client) {
        self.fetch = { id in try await client.workInfo(id: id) }
    }

    /// Fetches each followed work (sequentially; the client throttles requests).
    /// Stops early when AO3 starts rate limiting, keeping what was checked so far.
    public func check(_ entries: [LibraryEntry]) async -> UpdateCheckResult {
        var result = UpdateCheckResult()
        for entry in entries where entry.isFollowed {
            if Task.isCancelled { break }
            do {
                let fresh = try await fetch(entry.work.id)
                result.refreshed.append(fresh)
                // Compare with the last count the user has seen, so updates found
                // by an earlier check stay "new" until acknowledged.
                if fresh.chapterCount > entry.knownChapterCount {
                    result.updates.append(WorkUpdate(work: fresh, previousChapterCount: entry.knownChapterCount))
                }
            } catch let error as AO3Error {
                result.failures[entry.work.id] = error.localizedDescription
                if case .rateLimited = error { break }
            } catch {
                result.failures[entry.work.id] = error.localizedDescription
            }
        }
        return result
    }
}
