import SwiftUI
import AO3Kit

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = SearchQuery()
    /// The query actually sent; changing it reloads the result list.
    @State private var submitted: SubmittedQuery?
    @State private var showFilters = false

    struct SubmittedQuery: Equatable {
        let query: SearchQuery
        let token = UUID()
    }

    var body: some View {
        Group {
            if let submitted {
                PagedWorkList { page in try await model.search(submitted.query, page: page) }
                    .id(submitted.token)
            } else {
                ContentUnavailableView {
                    Label("Szukaj na AO3", systemImage: "text.magnifyingglass")
                } description: {
                    Text("Wpisz frazę albo ustaw filtry (fandom, relacje, tagi, ocena, długość). Bez logowania.")
                } actions: {
                    Button("Filtry") { showFilters = true }
                }
            }
        }
        .navigationTitle("Szukaj")
        .searchable(text: $query.text, prompt: "Tytuł, autor, słowa kluczowe")
        .onSubmit(of: .search) { submit() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showFilters = true } label: {
                    Image(systemName: hasFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Filtry")
            }
        }
        .sheet(isPresented: $showFilters) {
            SearchFiltersView(query: $query) {
                showFilters = false
                submit()
            }
        }
        .ao3Destinations()
    }

    private var hasFilters: Bool {
        var plain = SearchQuery(text: query.text)
        plain.sort = query.sort
        return plain != query
    }

    private func submit() {
        guard !query.isEmpty || query.rating != nil || query.completion != .any else { return }
        submitted = SubmittedQuery(query: query)
    }
}

struct SearchFiltersView: View {
    @Binding var query: SearchQuery
    let onSearch: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Tekst") {
                    TextField("Dowolny tekst", text: $query.text)
                    TextField("Tytuł", text: $query.title)
                    TextField("Autor", text: $query.author)
                }
                Section {
                    TextField("Fandomy", text: $query.fandoms)
                    TextField("Relacje (np. A/B)", text: $query.relationships)
                    TextField("Postacie", text: $query.characters)
                    TextField("Dodatkowe tagi", text: $query.additionalTags)
                    TextField("Wyklucz tagi", text: $query.excludedTags)
                } header: {
                    Text("Tagi")
                } footer: {
                    Text("Kilka tagów oddziel przecinkami.")
                }
                Section("Utwór") {
                    Picker("Ocena", selection: $query.rating) {
                        Text("Dowolna").tag(Rating?.none)
                        ForEach(Rating.allCases, id: \.self) { rating in
                            Text(rating.rawValue).tag(Rating?.some(rating))
                        }
                    }
                    Picker("Stan", selection: $query.completion) {
                        ForEach(SearchQuery.Completion.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Picker("Długość", selection: $query.words) {
                        Text("Dowolna").tag("")
                        Text("do 1 000 słów").tag("<1000")
                        Text("1 000 – 10 000").tag("1000-10000")
                        Text("10 000 – 50 000").tag("10000-50000")
                        Text("50 000 – 100 000").tag("50000-100000")
                        Text("ponad 100 000").tag(">100000")
                    }
                    Picker("Język", selection: $query.language) {
                        Text("Dowolny").tag("")
                        Text("Angielski").tag("en")
                        Text("Polski").tag("pl")
                        Text("Niemiecki").tag("de")
                        Text("Hiszpański").tag("es")
                        Text("Francuski").tag("fr")
                        Text("Rosyjski").tag("ru")
                        Text("Chiński").tag("zh")
                    }
                    Toggle("Tylko jednorozdziałowe", isOn: $query.singleChapter)
                }
                Section("Sortowanie") {
                    Picker("Sortuj według", selection: $query.sort) {
                        ForEach(SearchQuery.SortColumn.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Rosnąco", isOn: $query.ascending)
                }
                Section {
                    Button("Wyczyść filtry", role: .destructive) { query = SearchQuery(text: query.text) }
                }
            }
            .navigationTitle("Filtry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Szukaj", action: onSearch) }
            }
        }
    }
}
