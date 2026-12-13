import MessageUI
import SwiftUI
import AO3Kit

/// Choose chapters, then send them to Kindle, save them offline or share an EPUB.
struct SendSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let work: WorkSummary

    @State private var from = 1
    @State private var to = 1
    @State private var busy: String?
    @State private var epubURL: URL?
    @State private var showMail = false
    @State private var message: String?
    @State private var errorMessage: String?

    private var count: Int { max(1, work.chapterCount) }
    private var range: ClosedRange<Int> { min(from, to)...max(from, to) }

    var body: some View {
        NavigationStack {
            Form {
                if count > 1 {
                    Section {
                        Stepper("Od rozdziału: \(from)", value: $from, in: 1...count)
                        Stepper("Do rozdziału: \(to)", value: $to, in: 1...count)
                        quickRanges
                    } header: {
                        Text("Zakres (\(work.chapterLabel) rozdz.)")
                    }
                }

                Section {
                    Button {
                        Task { await sendToKindle() }
                    } label: {
                        Label("Wyślij na Kindle", systemImage: "paperplane.fill")
                    }
                    .disabled(busy != nil)
                    if model.kindleEmail.isEmpty {
                        Text("Ustaw adres Send to Kindle w Ustawieniach.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else if !MailComposeView.canSendMail {
                        Text("Na tym urządzeniu nie skonfigurowano aplikacji Mail. Użyj „Udostępnij EPUB” i wybierz aplikację Kindle albo inną aplikację pocztową.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Kindle")
                } footer: {
                    Text("Plik EPUB trafi na adres \(model.kindleEmail.isEmpty ? "…@kindle.com" : model.kindleEmail). Adres nadawcy musi być na liście zatwierdzonych w ustawieniach Amazon (Treści i urządzenia → Preferencje → Ustawienia dokumentów osobistych).")
                }

                Section("Inne") {
                    Button {
                        Task { await saveOffline() }
                    } label: {
                        Label("Zapisz offline w aplikacji", systemImage: "arrow.down.circle")
                    }
                    .disabled(busy != nil)

                    Button {
                        Task { await prepareEPUB() }
                    } label: {
                        Label("Przygotuj EPUB", systemImage: "doc.zipper")
                    }
                    .disabled(busy != nil)

                    if let epubURL {
                        ShareLink(item: epubURL) {
                            Label("Udostępnij \(epubURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                if let busy {
                    Section {
                        HStack {
                            ProgressView()
                            Text(busy).foregroundStyle(.secondary)
                        }
                    }
                }
                if let message {
                    Section { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle(work.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { dismiss() } }
            }
            .sheet(isPresented: $showMail) {
                if let epubURL {
                    MailComposeView(
                        recipient: model.kindleEmail,
                        subject: EPUBBuilder.bookTitle(for: work, chapters: range),
                        attachment: epubURL
                    ) { result in
                        showMail = false
                        if result == .sent {
                            model.update { $0.markSentToKindle(workID: work.id, through: range.upperBound) }
                            message = "Wysłano na Kindle (rozdz. \(range.lowerBound)–\(range.upperBound))."
                        }
                    }
                    .ignoresSafeArea()
                }
            }
            .onAppear(perform: suggestRange)
        }
    }

    @ViewBuilder
    private var quickRanges: some View {
        let entry = model.entry(for: work.id)
        HStack {
            Button("Całość") { from = 1; to = count }
            if let sent = entry?.sentToKindleThrough, sent < count {
                Spacer()
                Button("Niewysłane (\(sent + 1)–\(count))") { from = sent + 1; to = count }
            }
            if let progress = entry?.progress, progress.chapter > 1 {
                Spacer()
                Button("Od zakładki (\(progress.chapter)–\(count))") { from = progress.chapter; to = count }
            }
        }
        .buttonStyle(.bordered)
        .font(.footnote)
    }

    /// Default: chapters not yet sent, or the whole work.
    private func suggestRange() {
        to = count
        if let sent = model.entry(for: work.id)?.sentToKindleThrough, sent < count {
            from = sent + 1
        } else {
            from = 1
        }
    }

    private func prepareEPUB() async {
        busy = "Przygotowywanie EPUB…"
        errorMessage = nil
        message = nil
        defer { busy = nil }
        do {
            epubURL = try await model.makeEPUB(workID: work.id, chapters: range)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendToKindle() async {
        guard !model.kindleEmail.isEmpty else {
            errorMessage = "Najpierw ustaw adres Send to Kindle w Ustawieniach."
            return
        }
        await prepareEPUB()
        guard epubURL != nil else { return }
        if MailComposeView.canSendMail {
            showMail = true
        } else {
            message = "EPUB gotowy – użyj przycisku „Udostępnij” poniżej."
        }
    }

    private func saveOffline() async {
        busy = "Pobieranie z AO3…"
        errorMessage = nil
        message = nil
        defer { busy = nil }
        do {
            let saved = try await model.downloadOffline(workID: work.id, chapters: range)
            message = "Zapisano offline: \(saved) rozdz."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
