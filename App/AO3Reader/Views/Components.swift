import SwiftUI
import AO3Kit

/// Navigation targets shared by every tab.
struct TagRoute: Hashable {
    let name: String
}

struct ReaderRoute: Identifiable, Hashable {
    let workID: Int
    let chapter: Int?
    var id: Int { workID }
}

extension View {
    /// Registers the destinations used inside each tab's NavigationStack.
    func ao3Destinations() -> some View {
        navigationDestination(for: WorkSummary.self) { WorkDetailView(work: $0) }
            .navigationDestination(for: TagRoute.self) { route in
                TagWorksView(tag: route.name)
            }
    }

    func workSwipeActions(_ work: WorkSummary) -> some View {
        modifier(WorkSwipeActions(work: work))
    }
}

struct WorkSwipeActions: ViewModifier {
    @Environment(AppModel.self) private var model
    let work: WorkSummary

    func body(content: Content) -> some View {
        let status = model.entry(for: work.id)?.status
        content
            .swipeActions(edge: .leading) {
                if status == .toRead {
                    Button { model.update { $0.setStatus(nil, for: work) } } label: {
                        Label("Usuń z kolejki", systemImage: "bookmark.slash")
                    }
                    .tint(.gray)
                } else {
                    Button { model.update { $0.setStatus(.toRead, for: work) } } label: {
                        Label("Na później", systemImage: "bookmark")
                    }
                    .tint(.blue)
                }
            }
            .swipeActions(edge: .trailing) {
                if status == .read {
                    Button { model.update { $0.setStatus(nil, for: work) } } label: {
                        Label("Nieprzeczytane", systemImage: "arrow.uturn.backward")
                    }
                    .tint(.gray)
                } else {
                    Button { model.update { $0.markRead(work) } } label: {
                        Label("Przeczytane", systemImage: "checkmark")
                    }
                    .tint(.green)
                }
            }
    }
}

/// Wrapping row layout for tag chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct TagChip: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }
}

struct RatingBadge: View {
    let rating: Rating

    var color: Color {
        switch rating {
        case .general: return .green
        case .teen: return .yellow
        case .mature: return .orange
        case .explicit: return .red
        case .notRated: return .gray
        }
    }

    var body: some View {
        Text(rating.shortLabel)
            .font(.caption2.bold())
            .frame(width: 20, height: 20)
            .background(color, in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(.white)
            .accessibilityLabel(rating.rawValue)
    }
}

extension Color {
    /// "#rrggbb" -> Color.
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 0xff) / 255,
                  green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }
}

extension Int {
    /// 12345 -> "12 345"
    var grouped: String { formatted(.number.locale(Locale(identifier: "pl_PL"))) }
}
