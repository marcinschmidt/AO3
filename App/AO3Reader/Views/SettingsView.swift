import SwiftUI
import AO3Kit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var username = ""
    @State private var password = ""
    @State private var rememberPassword = true
    @State private var isLoggingIn = false
    @State private var loginError: String?
    @State private var newHiddenTag = ""
    @State private var confirmDeleteOffline = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TextField("nazwa@kindle.com", text: $model.kindleEmail)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Toggle("Dołączaj notatki autora", isOn: $model.includeAuthorNotes)
            } header: {
                Text("Kindle")
            } footer: {
                Text("Adres Send to Kindle znajdziesz na amazon.com → Treści i urządzenia → Preferencje → Ustawienia dokumentów osobistych. Dodaj tam swój adres e-mail (ten, z którego wysyła aplikacja Mail) do listy zatwierdzonych nadawców.")
            }

            Section("Czytnik") {
                NavigationLink("Wygląd tekstu") { ReaderStyleSheet() }
                Toggle("Zapisuj otwierane utwory offline", isOn: $model.cacheOpenedWorks)
            }

            Section {
                Toggle("Ukrywaj przeczytane w wynikach", isOn: $model.hideReadInSearch)
                ForEach(model.library.hiddenTags.sorted(), id: \.self) { tag in
                    Text(tag)
                }
                .onDelete { offsets in
                    let tags = model.library.hiddenTags.sorted()
                    model.update { library in
                        for index in offsets { library.hiddenTags.remove(tags[index]) }
                    }
                }
                HStack {
                    TextField("Dodaj tag do ukrycia", text: $newHiddenTag)
                        .textInputAutocapitalization(.never)
                    Button("Dodaj") {
                        let tag = newHiddenTag.trimmingCharacters(in: .whitespaces)
                        if !tag.isEmpty { model.update { $0.hiddenTags.insert(tag) } }
                        newHiddenTag = ""
                    }
                    .disabled(newHiddenTag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Filtry wyników")
            } footer: {
                Text("Utwory z ukrytymi tagami nie pojawiają się w wynikach wyszukiwania ani na listach tagów. Tag możesz też ukryć, przytrzymując go na ekranie utworu.")
            }

            loginSection

            Section("Dane") {
                LabeledContent("Pobrane utwory", value: "\(model.downloadedWorks.count) · \(ByteCountFormatter.string(fromByteCount: Int64(model.offline.totalSize()), countStyle: .file))")
                Button("Usuń wszystkie pobrane", role: .destructive) { confirmDeleteOffline = true }
                    .disabled(model.downloadedWorks.isEmpty)
                Button("Wyczyść historię", role: .destructive) { model.update { $0.clearHistory() } }
                    .disabled(model.library.history.isEmpty)
            }

            Section {
                Text("Aplikacja korzysta z publicznych stron Archive of Our Own, wysyłając zapytania w wolnym tempie (najwyżej jedno na 3 sekundy). Teksty należą do ich autorów: pobrane pliki są tylko do prywatnego czytania.")
                    .font(.footnote)
                Link("Wesprzyj AO3 (Organization for Transformative Works)", destination: URL(string: "https://www.transformativeworks.org/donate/")!)
                    .font(.footnote)
            } header: {
                Text("O aplikacji")
            }
        }
        .navigationTitle("Ustawienia")
        .confirmationDialog("Usunąć wszystkie pobrane utwory?", isPresented: $confirmDeleteOffline, titleVisibility: .visible) {
            Button("Usuń", role: .destructive) { model.deleteAllOffline() }
        }
    }

    private var loginSection: some View {
        Section {
            if let user = model.loggedInUser {
                LabeledContent("Zalogowano jako", value: user)
                Button("Wyloguj", role: .destructive) { Task { await model.logout() } }
            } else {
                TextField("Nazwa użytkownika lub e-mail", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Hasło", text: $password)
                    .textContentType(.password)
                Toggle("Zapamiętaj hasło (pęk kluczy)", isOn: $rememberPassword)
                Button {
                    Task { await login() }
                } label: {
                    HStack {
                        Text("Zaloguj")
                        if isLoggingIn { Spacer(); ProgressView() }
                    }
                }
                .disabled(username.isEmpty || password.isEmpty || isLoggingIn)
                if let loginError {
                    Text(loginError).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Konto AO3 (opcjonalne)")
        } footer: {
            Text("Logowanie nie jest potrzebne – biblioteka, kolejka, obserwowanie i wysyłka działają lokalnie. Konto daje jedynie dostęp do utworów, które autorzy udostępnili tylko zalogowanym. Hasło trafia wyłącznie do AO3. Zaproszenie do założenia konta można dostać bezpłatnie przez kolejkę na archiveofourown.org/invite_requests.")
        }
    }

    private func login() async {
        isLoggingIn = true
        loginError = nil
        defer { isLoggingIn = false }
        do {
            try await model.login(username: username, password: password, remember: rememberPassword)
            password = ""
        } catch {
            loginError = error.localizedDescription
        }
    }
}
