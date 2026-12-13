import Foundation
import AO3Kit

// Small command-line front end for AO3Kit, handy for testing on a Mac or Linux.
//
//   ao3-cli search <text> [--page N]
//   ao3-cli info <workID>
//   ao3-cli chapters <workID>
//   ao3-cli epub <workID> [--chapters 3-7] [--no-notes] [-o directory]

func usage() -> Never {
    print("""
    Użycie:
      ao3-cli search <tekst> [--page N]
      ao3-cli info <ID utworu>
      ao3-cli chapters <ID utworu>
      ao3-cli epub <ID utworu> [--chapters 3-7] [--no-notes] [-o katalog]
    """)
    exit(2)
}

func option(_ name: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}

func parseRange(_ text: String) -> ClosedRange<Int>? {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    if parts.count == 1 { return parts[0]...parts[0] }
    if parts.count == 2, parts[0] <= parts[1] { return parts[0]...parts[1] }
    return nil
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first, args.count >= 2 else { usage() }
let client = AO3Client()

do {
    switch command {
    case "search":
        let page = option("--page", in: args).flatMap(Int.init) ?? 1
        let result = try await client.search(SearchQuery(text: args[1]), page: page)
        print("Wyniki: \(result.totalResults.map(String.init) ?? "?"), strona \(result.page)")
        for work in result.works {
            print("\(work.id)\t[\(work.rating.shortLabel)] \(work.title) — \(work.authorLine) (\(work.words) słów, \(work.chapterLabel))")
        }
    case "info":
        guard let id = Int(args[1]) else { usage() }
        let work = try await client.workInfo(id: id)
        print("\(work.title) — \(work.authorLine)")
        print("Fandom: \(work.fandoms.joined(separator: ", "))")
        print("Ocena: \(work.rating.rawValue); słowa: \(work.words); rozdziały: \(work.chapterLabel); aktualizacja: \(work.updated)")
        print("\n\(work.summary)")
    case "chapters":
        guard let id = Int(args[1]) else { usage() }
        for chapter in try await client.chapterIndex(workID: id) {
            print("\(chapter.index). \(chapter.title) (\(chapter.date))")
        }
    case "epub":
        guard let id = Int(args[1]) else { usage() }
        let range = option("--chapters", in: args).flatMap(parseRange)
        let work: WorkDetail
        if let range {
            work = try await client.work(id: id, chapters: range)
        } else {
            work = try await client.work(id: id, fullWork: true)
        }
        let builder = EPUBBuilder(options: .init(includeAuthorNotes: !args.contains("--no-notes")))
        let directory = URL(fileURLWithPath: option("-o", in: args) ?? FileManager.default.currentDirectoryPath)
        let url = try builder.write(work, to: directory)
        print("Zapisano \(url.path) (\(work.chapters.count) rozdz.)")
    default:
        usage()
    }
} catch {
    FileHandle.standardError.write(Data("Błąd: \(error.localizedDescription)\n".utf8))
    exit(1)
}
