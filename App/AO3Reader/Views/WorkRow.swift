import SwiftUI
import AO3Kit

struct WorkRow: View {
    @Environment(AppModel.self) private var model
    let work: WorkSummary

    var body: some View {
        let entry = model.entry(for: work.id)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                RatingBadge(rating: work.rating)
                Text(work.title)
                    .font(.headline)
                    .lineLimit(2)
                if work.restricted {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Tylko dla zalogowanych")
                }
                Spacer(minLength: 0)
                statusIcon(entry)
            }
            Text(work.authorLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !work.fandoms.isEmpty {
                Text(work.fandoms.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if !work.relationships.isEmpty {
                Text(work.relationships.prefix(3).joined(separator: " · "))
                    .font(.caption)
                    .lineLimit(1)
            }
            HStack(spacing: 10) {
                Label(work.words.grouped, systemImage: "text.word.spacing")
                Label(work.chapterLabel, systemImage: work.isComplete ? "checkmark.circle" : "ellipsis.circle")
                Label(work.kudos.grouped, systemImage: "heart")
                if let entry, entry.newChapterCount > 0 {
                    Text("+\(entry.newChapterCount) nowe")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .background(.red, in: Capsule())
                }
                Spacer(minLength: 0)
                Text(work.updated)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statusIcon(_ entry: LibraryEntry?) -> some View {
        switch entry?.status {
        case .read:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .reading:
            Image(systemName: "book.fill").foregroundStyle(.orange)
        case .toRead:
            Image(systemName: "bookmark.fill").foregroundStyle(.blue)
        case .dropped:
            Image(systemName: "xmark.circle").foregroundStyle(.gray)
        case nil:
            EmptyView()
        }
    }
}
