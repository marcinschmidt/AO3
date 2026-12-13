import SwiftUI
import AO3Kit

/// List of works loaded page by page ("Załaduj więcej" instead of endless
/// scrolling keeps the number of AO3 requests low).
struct PagedWorkList: View {
    @Environment(AppModel.self) private var model
    let loader: (Int) async throws -> SearchPage

    @State private var works: [WorkSummary] = []
    @State private var nextPage = 1
    @State private var hasMore = true
    @State private var total: Int?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        let visible = model.library.filter(works, hideRead: model.hideReadInSearch)
        List {
            if let total {
                let hidden = works.count - visible.count
                Text(hidden > 0 ? "Wyników: \(total.grouped) · ukryte przez filtry: \(hidden)" : "Wyników: \(total.grouped)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(visible) { work in
                NavigationLink(value: work) { WorkRow(work: work) }
                    .workSwipeActions(work)
            }
            if let errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage).foregroundStyle(.red)
                    Button("Spróbuj ponownie") { Task { await loadMore() } }
                }
            } else if hasMore && !works.isEmpty {
                HStack {
                    Spacer()
                    if isLoading {
                        ProgressView()
                    } else {
                        Button("Załaduj więcej") { Task { await loadMore() } }
                    }
                    Spacer()
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if isLoading && works.isEmpty {
                ProgressView("Wczytywanie…")
            } else if !isLoading && works.isEmpty && !hasMore && errorMessage == nil {
                ContentUnavailableView("Brak wyników", systemImage: "magnifyingglass")
            }
        }
        .task {
            if works.isEmpty && hasMore { await loadMore() }
        }
    }

    private func loadMore() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await loader(nextPage)
            let known = Set(works.map(\.id))
            works += page.works.filter { !known.contains($0.id) }
            total = page.totalResults ?? total
            hasMore = page.hasNextPage
            nextPage += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct TagWorksView: View {
    @Environment(AppModel.self) private var model
    let tag: String

    var body: some View {
        PagedWorkList { page in try await model.works(tagged: tag, page: page) }
            .navigationTitle(tag)
            .navigationBarTitleDisplayMode(.inline)
    }
}
