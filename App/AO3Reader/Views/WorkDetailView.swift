import SwiftUI
import AO3Kit

struct WorkDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var work: WorkSummary
    @State private var reader: ReaderRoute?
    @State private var showSendSheet = false
    @State private var showNewShelf = false
    @State private var newShelfName = ""
    @State private var noteDraft = ""
    @State private var offlineChapters: [Int] = []
    @State private var isRefreshing = false
    @State private var errorMessage: String?

    init(work: WorkSummary) {
        _work = State(initialValue: work)
    }

    var body: some View {
        let entry = model.entry(for: work.id)
        List {
            header
            actions(entry)
            libraryControls(entry)
            if !work.summary.isEmpty {
                Section("Streszczenie") {
                    Text(work.summary)
                        .textSelection(.enabled)
                }
            }
            tags
            stats
            Section {
                Link(destination: work.url) {
                    Label("Otwórz na AO3", systemImage: "safari")
                }
                ShareLink(item: work.url) {
                    Label("Udostępnij link", systemImage: "square.and.arrow.up")
                }
            }
        }
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    if isRefreshing { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                }
                .accessibilityLabel("Odśwież informacje")
            }
        }
        .fullScreenCover(item: $reader, onDismiss: loadOfflineState) { route in
            ReaderView(route: route)
        }
        .sheet(isPresented: $showSendSheet, onDismiss: loadOfflineState) {
            SendSheet(work: work)
        }
        .alert("Nowa półka", isPresented: $showNewShelf) {
            TextField("Nazwa", text: $newShelfName)
            Button("Dodaj") {
                let name = newShelfName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { model.update { $0.toggleShelf(name, for: work) } }
                newShelfName = ""
            }
            Button("Anuluj", role: .cancel) { newShelfName = "" }
        }
        .alert("Błąd", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            if let stored = entry?.work, stored.chapterCount > work.chapterCount { work = stored }
            noteDraft = entry?.note ?? ""
            loadOfflineState()
            if (entry?.newChapterCount ?? 0) > 0 { model.update { $0.acknowledgeUpdates(workID: work.id) } }
        }
    }

    // MARK: - Sections

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    RatingBadge(rating: work.rating)
                    Text(work.title).font(.title2.bold())
                }
                Text(work.authorLine).foregroundStyle(.secondary)
                Text(work.fandoms.joined(separator: ", ")).font(.subheadline)
                if work.restricted {
                    Label(model.loggedInUser == nil
                          ? "Autor udostępnił ten utwór tylko zalogowanym użytkownikom AO3."
                          : "Utwór tylko dla zalogowanych.",
                          systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(work.series, id: \.id) { series in
                    Text("Część \(series.part) serii „\(series.name)”")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func actions(_ entry: LibraryEntry?) -> some View {
        Section {
            Button {
                reader = ReaderRoute(workID: work.id, chapter: nil)
            } label: {
                if let progress = entry?.progress, progress.chapter > 1 || progress.fraction > 0.02 {
                    Label("Czytaj dalej (rozdz. \(progress.chapter))", systemImage: "book")
                } else {
                    Label("Czytaj", systemImage: "book")
                }
            }
            .disabled(work.restricted && model.loggedInUser == nil)

            Button {
                showSendSheet = true
            } label: {
                Label("Wyślij na Kindle / pobierz…", systemImage: "paperplane")
            }
            .disabled(work.restricted && model.loggedInUser == nil)

            if !offlineChapters.isEmpty {
                HStack {
                    Label(offlineLabel, systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Usuń", role: .destructive) {
                        model.deleteOffline(workID: work.id)
                        loadOfflineState()
                    }
                    .buttonStyle(.borderless)
                }
                .font(.footnote)
            }
            if let sent = entry?.sentToKindleThrough {
                Label("Wysłano na Kindle rozdziały do \(sent).", systemImage: "checkmark.seal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func libraryControls(_ entry: LibraryEntry?) -> some View {
        Section("Moja biblioteka") {
            Picker("Status", selection: Binding(
                get: { entry?.status },
                set: { status in model.update { $0.setStatus(status, for: work) } }
            )) {
                Text("Brak").tag(ReadingStatus?.none)
                ForEach(ReadingStatus.allCases, id: \.self) { status in
                    Text(status.label).tag(ReadingStatus?.some(status))
                }
            }

            Toggle(isOn: Binding(
                get: { entry?.isFollowed ?? false },
                set: { model.setFollowed($0, work: work) }
            )) {
                Label("Obserwuj nowe rozdziały", systemImage: "bell")
            }
            .disabled(work.isComplete && !(entry?.isFollowed ?? false))

            Menu {
                ForEach(model.library.shelves, id: \.self) { shelf in
                    Button {
                        model.update { $0.toggleShelf(shelf, for: work) }
                    } label: {
                        if entry?.shelves.contains(shelf) == true {
                            Label(shelf, systemImage: "checkmark")
                        } else {
                            Text(shelf)
                        }
                    }
                }
                Divider()
                Button("Nowa półka…") { showNewShelf = true }
            } label: {
                HStack {
                    Label("Półki", systemImage: "books.vertical")
                    Spacer()
                    Text(entry?.shelves.sorted().joined(separator: ", ") ?? "")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            TextField("Notatka", text: $noteDraft, axis: .vertical)
                .lineLimit(1...5)
                .onSubmit { saveNote() }
                .onChange(of: noteDraft) { _, _ in saveNote() }
        }
    }

    private var tags: some View {
        Section("Tagi") {
            tagGroup("Ostrzeżenia", work.warnings, tint: .red)
            tagGroup("Kategoria", work.categories, tint: .purple)
            tagGroup("Relacje", work.relationships, tint: .pink)
            tagGroup("Postacie", work.characters, tint: .blue)
            tagGroup("Dodatkowe", work.freeforms, tint: .secondary)
            tagGroup("Fandom", work.fandoms, tint: .teal)
        }
    }

    @ViewBuilder
    private func tagGroup(_ title: String, _ values: [String], tint: Color) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(values, id: \.self) { tag in
                        NavigationLink(value: TagRoute(name: tag)) {
                            TagChip(text: tag, tint: tint)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Ukrywaj utwory z tym tagiem") {
                                model.update { $0.hiddenTags.insert(tag) }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var stats: some View {
        Section("Statystyki") {
            LabeledContent("Język", value: work.language)
            LabeledContent("Słowa", value: work.words.grouped)
            LabeledContent("Rozdziały", value: work.chapterLabel)
            LabeledContent("Aktualizacja", value: work.updated)
            LabeledContent("Kudosy", value: work.kudos.grouped)
            LabeledContent("Zakładki", value: work.bookmarks.grouped)
            LabeledContent("Wyświetlenia", value: work.hits.grouped)
            LabeledContent("Czas czytania", value: readingTime)
        }
    }

    // MARK: - Helpers

    private var readingTime: String {
        let minutes = max(1, work.words / 230)
        return minutes < 60 ? "ok. \(minutes) min" : "ok. \(minutes / 60) h \(minutes % 60) min"
    }

    private var offlineLabel: String {
        guard let first = offlineChapters.first, let last = offlineChapters.last else { return "" }
        if offlineChapters.count >= work.chapterCount { return "Zapisano offline (całość)" }
        return offlineChapters.count == last - first + 1
            ? "Offline: rozdz. \(first)–\(last)"
            : "Offline: \(offlineChapters.count) rozdz."
    }

    private func loadOfflineState() {
        offlineChapters = model.offline.storedChapters(workID: work.id)
        if let stored = model.entry(for: work.id)?.work, stored.chapterCount >= work.chapterCount { work = stored }
    }

    private func saveNote() {
        let current = model.entry(for: work.id)?.note ?? ""
        if current != noteDraft { model.update { $0.setNote(noteDraft, for: work) } }
    }

    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            work = try await model.refreshInfo(workID: work.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
