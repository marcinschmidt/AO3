import SwiftUI
import AO3Kit

enum LibrarySection: String, CaseIterable, Identifiable {
    case reading = "Czytam"
    case toRead = "Do przeczytania"
    case read = "Przeczytane"
    case dropped = "Porzucone"
    case shelves = "Półki"
    case downloaded = "Pobrane"
    case history = "Historia"

    var id: String { rawValue }

    var status: ReadingStatus? {
        switch self {
        case .reading: return .reading
        case .toRead: return .toRead
        case .read: return .read
        case .dropped: return .dropped
        default: return nil
        }
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var section: LibrarySection = .reading

    var body: some View {
        List {
            switch section {
            case .reading, .toRead, .read, .dropped:
                let entries = model.library.entries(with: section.status!)
                ForEach(entries) { entry in
                    NavigationLink(value: entry.work) { WorkRow(work: entry.work) }
                        .workSwipeActions(entry.work)
                }
            case .shelves:
                ForEach(model.library.shelves, id: \.self) { shelf in
                    Section(shelf) {
                        ForEach(model.library.entries(onShelf: shelf)) { entry in
                            NavigationLink(value: entry.work) { WorkRow(work: entry.work) }
                                .swipeActions {
                                    Button("Usuń z półki", role: .destructive) {
                                        model.update { $0.toggleShelf(shelf, for: entry.work) }
                                    }
                                }
                        }
                    }
                }
            case .downloaded:
                ForEach(model.downloadedWorks) { work in
                    NavigationLink(value: work) { WorkRow(work: work) }
                        .swipeActions {
                            Button(role: .destructive) { model.deleteOffline(workID: work.id) } label: {
                                Label("Usuń", systemImage: "trash")
                            }
                        }
                }
            case .history:
                ForEach(Array(model.library.history.enumerated()), id: \.offset) { _, item in
                    if let work = model.entry(for: item.workID)?.work {
                        NavigationLink(value: work) {
                            VStack(alignment: .leading) {
                                Text(item.title).font(.headline)
                                Text("Rozdział \(item.chapter) · \(item.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(item.title).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            if isEmpty {
                ContentUnavailableView(section.rawValue, systemImage: "books.vertical",
                                       description: Text(emptyHint))
            }
        }
        .navigationTitle("Biblioteka")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("Sekcja", selection: $section) {
                    ForEach(LibrarySection.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .ao3Destinations()
    }

    private var isEmpty: Bool {
        switch section {
        case .shelves: return model.library.shelves.isEmpty
        case .downloaded: return model.downloadedWorks.isEmpty
        case .history: return model.library.history.isEmpty
        default: return model.library.entries(with: section.status!).isEmpty
        }
    }

    private var emptyHint: String {
        switch section {
        case .toRead: return "Przesuń utwór w wynikach w prawo, aby dodać go do kolejki."
        case .read: return "Przesuń utwór w lewo, aby oznaczyć go jako przeczytany."
        case .shelves: return "Dodawaj utwory do własnych półek na ekranie utworu."
        case .downloaded: return "Utwory zapisane offline pojawią się tutaj."
        case .history: return "Tu zobaczysz ostatnio czytane rozdziały."
        default: return "Brak utworów."
        }
    }
}
