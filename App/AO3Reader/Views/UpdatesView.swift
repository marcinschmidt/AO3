import SwiftUI
import AO3Kit

/// Followed works and their new chapters (replacement for AO3 subscriptions).
struct UpdatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                Button {
                    Task { await model.checkForUpdates(notify: false) }
                } label: {
                    HStack {
                        Label("Sprawdź teraz", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if model.isCheckingUpdates { ProgressView() }
                    }
                }
                .disabled(model.isCheckingUpdates || model.library.followed.isEmpty)
                if let date = model.lastUpdateCheck {
                    Text("Ostatnie sprawdzenie: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !model.lastUpdateFailures.isEmpty {
                    Text("Nie udało się sprawdzić \(model.lastUpdateFailures.count) utworów: \(model.lastUpdateFailures.values.first ?? "")")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Aplikacja sprawdza obserwowane utwory również w tle (kilka razy dziennie, gdy pozwoli na to iOS). Każdy utwór to jedno zapytanie do AO3.")
            }

            Section("Obserwowane") {
                ForEach(model.library.followed) { entry in
                    NavigationLink(value: entry.work) { WorkRow(work: entry.work) }
                        .swipeActions(edge: .leading) {
                            if entry.newChapterCount > 0 {
                                Button("Widziane") { model.update { $0.acknowledgeUpdates(workID: entry.id) } }
                                    .tint(.blue)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Nie obserwuj", role: .destructive) { model.setFollowed(false, work: entry.work) }
                        }
                }
            }
        }
        .overlay {
            if model.library.followed.isEmpty {
                ContentUnavailableView("Brak obserwowanych", systemImage: "bell.slash",
                                       description: Text("Na ekranie utworu w trakcie pisania włącz „Obserwuj nowe rozdziały”."))
            }
        }
        .navigationTitle("Nowości")
        .refreshable { await model.checkForUpdates(notify: false) }
        .ao3Destinations()
    }
}
