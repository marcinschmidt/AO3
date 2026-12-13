import SwiftUI
import WebKit
import AO3Kit

struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let route: ReaderRoute

    @State private var work: WorkDetail?
    @State private var position = 0
    /// Scroll position applied when the page (re)loads.
    @State private var restoreFraction = 0.0
    /// Latest scroll position reported by the page.
    @State private var currentFraction = 0.0
    @State private var showStyle = false
    @State private var isDownloading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: model.readerStyle.backgroundHex).ignoresSafeArea()
                content
            }
            .toolbar { toolbar }
            .toolbarBackground(Color(hex: model.readerStyle.backgroundHex), for: .navigationBar, .bottomBar)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showStyle) {
                NavigationStack { ReaderStyleSheet() }
                    .presentationDetents([.medium, .large])
            }
        }
        .preferredColorScheme(model.readerStyle.isDark ? .dark : .light)
        .task { await load(preferOffline: true) }
        .onChange(of: model.readerStyle) { _, _ in restoreFraction = currentFraction }
        .onDisappear { model.saveNow() }
    }

    @ViewBuilder
    private var content: some View {
        if let work, work.chapters.indices.contains(position) {
            let chapter = work.chapters[position]
            VStack(spacing: 0) {
                if work.chapters.count < work.info.chapterCount {
                    missingChaptersBanner(work)
                }
                ReaderWebView(
                    html: ReaderDocument.html(for: chapter, of: work.info, style: model.readerStyle,
                                              restoreFraction: restoreFraction,
                                              showNotes: model.includeAuthorNotes)
                ) { fraction in
                    currentFraction = fraction
                    model.update { $0.recordReading(work.info, chapter: chapter.index, fraction: fraction) }
                }
            }
        } else if let errorMessage {
            ContentUnavailableView {
                Label("Nie udało się otworzyć", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Spróbuj ponownie") { Task { await load(preferOffline: false) } }
                Button("Zamknij") { dismiss() }
            }
        } else {
            ProgressView("Wczytywanie…")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Zamknij")
        }
        ToolbarItem(placement: .principal) {
            if let work, work.chapters.indices.contains(position) {
                Menu {
                    Picker("Rozdział", selection: chapterSelection) {
                        ForEach(Array(work.chapters.enumerated()), id: \.offset) { offset, chapter in
                            Text(chapter.title).tag(offset)
                        }
                    }
                } label: {
                    VStack(spacing: 0) {
                        Text(work.info.title).font(.subheadline.bold()).lineLimit(1)
                        Text("Rozdz. \(work.chapters[position].index) z \(work.info.chapterLabel)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color(hex: model.readerStyle.textHex))
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showStyle = true } label: { Image(systemName: "textformat.size") }
                .accessibilityLabel("Wygląd tekstu")
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button { go(to: position - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(position == 0)
                .accessibilityLabel("Poprzedni rozdział")
            Spacer()
            Button { adjustFont(-1) } label: { Image(systemName: "textformat.size.smaller") }
                .accessibilityLabel("Mniejsza czcionka")
            Text("\(Int(model.readerStyle.fontSize)) pt").font(.caption).monospacedDigit()
            Button { adjustFont(1) } label: { Image(systemName: "textformat.size.larger") }
                .accessibilityLabel("Większa czcionka")
            Spacer()
            Button { go(to: position + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(work.map { position >= $0.chapters.count - 1 } ?? true)
                .accessibilityLabel("Następny rozdział")
        }
    }

    private func missingChaptersBanner(_ work: WorkDetail) -> some View {
        HStack {
            Text("Offline: \(work.chapters.count) z \(work.info.chapterCount) rozdz.")
                .font(.footnote)
            Spacer()
            if isDownloading {
                ProgressView()
            } else {
                Button("Pobierz wszystkie") { Task { await load(preferOffline: false) } }
                    .font(.footnote.bold())
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.thinMaterial)
    }

    private var chapterSelection: Binding<Int> {
        Binding(get: { position }, set: { go(to: $0) })
    }

    private func adjustFont(_ delta: Double) {
        let range = ReaderStyle.fontSizeRange
        model.readerStyle.fontSize = min(max(model.readerStyle.fontSize + delta, range.lowerBound), range.upperBound)
    }

    private func go(to newPosition: Int) {
        guard let work, work.chapters.indices.contains(newPosition) else { return }
        position = newPosition
        restoreFraction = 0
        currentFraction = 0
        model.update { $0.recordReading(work.info, chapter: work.chapters[newPosition].index, fraction: 0) }
    }

    private func load(preferOffline: Bool) async {
        errorMessage = nil
        isDownloading = !preferOffline
        defer { isDownloading = false }
        do {
            let detail = try await model.readableWork(id: route.workID, preferOffline: preferOffline)
            guard !detail.chapters.isEmpty else {
                errorMessage = "Utwór nie zawiera rozdziałów."
                return
            }
            let progress = model.entry(for: route.workID)?.progress
            let target = route.chapter ?? progress?.chapter ?? 1
            let newPosition = detail.chapters.firstIndex { $0.index == target } ?? 0
            let fraction = progress?.chapter == detail.chapters[newPosition].index ? (progress?.fraction ?? 0) : 0
            work = detail
            position = newPosition
            restoreFraction = fraction
            currentFraction = fraction
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// WKWebView showing one chapter; reports scroll progress (0...1).
struct ReaderWebView: UIViewRepresentable {
    let html: String
    let onProgress: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onProgress: onProgress) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: ReaderDocument.progressHandler)
        configuration.dataDetectorTypes = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        if context.coordinator.loadedHTML != html {
            context.coordinator.loadedHTML = html
            view.loadHTMLString(html, baseURL: AO3Client.defaultBaseURL)
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: ReaderDocument.progressHandler)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onProgress: (Double) -> Void
        var loadedHTML: String?

        init(onProgress: @escaping (Double) -> Void) {
            self.onProgress = onProgress
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let value = message.body as? NSNumber {
                onProgress(value.doubleValue)
            }
        }

        /// Links inside the text open in Safari instead of replacing the chapter.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

struct ReaderStyleSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Rozmiar tekstu") {
                HStack {
                    Image(systemName: "textformat.size.smaller")
                    Slider(value: $model.readerStyle.fontSize, in: ReaderStyle.fontSizeRange, step: 1)
                    Image(systemName: "textformat.size.larger")
                }
                Text("\(Int(model.readerStyle.fontSize)) pt")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Wygląd") {
                Picker("Motyw", selection: $model.readerStyle.theme) {
                    ForEach(ReaderStyle.Theme.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Krój", selection: $model.readerStyle.font) {
                    ForEach(ReaderStyle.Font.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                VStack(alignment: .leading) {
                    Text("Interlinia: \(model.readerStyle.lineHeight, specifier: "%.2f")")
                    Slider(value: $model.readerStyle.lineHeight, in: 1.1...2.2, step: 0.05)
                }
                VStack(alignment: .leading) {
                    Text("Marginesy: \(Int(model.readerStyle.margin)) pt")
                    Slider(value: $model.readerStyle.margin, in: 8...56, step: 2)
                }
                Toggle("Wyjustuj tekst", isOn: $model.readerStyle.justify)
                Toggle("Pokazuj notatki autora", isOn: $model.includeAuthorNotes)
            }
            Section {
                Button("Przywróć domyślne") { model.readerStyle = ReaderStyle() }
            }
        }
        .navigationTitle("Wygląd tekstu")
        .navigationBarTitleDisplayMode(.inline)
    }
}
