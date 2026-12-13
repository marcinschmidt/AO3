import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            NavigationStack { SearchView() }
                .tabItem { Label("Szukaj", systemImage: "magnifyingglass") }
            NavigationStack { LibraryView() }
                .tabItem { Label("Biblioteka", systemImage: "books.vertical") }
            NavigationStack { UpdatesView() }
                .tabItem { Label("Nowości", systemImage: "bell") }
                .badge(model.library.totalNewChapters)
            NavigationStack { SettingsView() }
                .tabItem { Label("Ustawienia", systemImage: "gearshape") }
        }
    }
}
