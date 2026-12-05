import SwiftUI

@main
struct MusicAppApp: App {
    @State private var authManager = AuthManager()
    @State private var dataProvider = DataProvider()
    @State private var discoverProvider = DiscoverProvider()
    @State private var audioManager = AudioPlayerManager()

    var body: some Scene {
        WindowGroup {
            Group {
                if authManager.isLoading {
                    ProgressView()
                } else if authManager.isAuthenticated {
                    ContentView()
                } else {
                    LoginView()
                }
            }
            .environment(authManager)
            .environment(dataProvider)
            .environment(discoverProvider)
            .environment(audioManager)
            // The Theme palette is light-only; force light rendering so system
            // surfaces (materials, forms, menus, bars) match it in dark mode too.
            .preferredColorScheme(.light)
            .task {
                await authManager.checkSession()
                await dataProvider.loadAll()
                await discoverProvider.loadAll()
                audioManager.restoreState(from: dataProvider.works)
            }
        }
    }
}
