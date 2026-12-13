import Foundation

/// Downloaded works kept on the device for offline reading.
/// Each work is one JSON file; downloading more chapters later merges them in.
public struct OfflineStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private func fileURL(_ workID: Int) -> URL {
        directory.appendingPathComponent("work-\(workID).json")
    }

    /// Saves the work, merging with chapters already stored. Returns the merged work.
    @discardableResult
    public func save(_ work: WorkDetail) throws -> WorkDetail {
        var merged = work
        if let existing = try load(workID: work.info.id) {
            var byIndex = Dictionary(existing.chapters.map { ($0.index, $0) }, uniquingKeysWith: { $1 })
            for chapter in work.chapters { byIndex[chapter.index] = chapter }
            merged.chapters = byIndex.values.sorted { $0.index < $1.index }
            if merged.published.isEmpty { merged.published = existing.published }
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(merged).write(to: fileURL(work.info.id), options: .atomic)
        return merged
    }

    public func load(workID: Int) throws -> WorkDetail? {
        let url = fileURL(workID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(WorkDetail.self, from: Data(contentsOf: url))
    }

    /// Chapter indices available offline for a work.
    public func storedChapters(workID: Int) -> [Int] {
        ((try? load(workID: workID))?.chapters.map(\.index)) ?? []
    }

    public func delete(workID: Int) throws {
        let url = fileURL(workID)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// IDs of all downloaded works.
    public func storedWorkIDs() -> [Int] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return files.compactMap { name in
            guard name.hasPrefix("work-"), name.hasSuffix(".json") else { return nil }
            return Int(name.dropFirst(5).dropLast(5))
        }.sorted()
    }

    /// Bytes used by downloads.
    public func totalSize() -> Int {
        storedWorkIDs().reduce(0) { sum, id in
            let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL(id).path)
            return sum + ((attributes?[.size] as? NSNumber)?.intValue ?? 0)
        }
    }
}
