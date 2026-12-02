import SwiftUI

@main
struct LiteTuneApp: App {
    @StateObject private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            ContentView(
                browser: container.browser,
                playlistStore: container.playlistStore,
                settings: container.settings
            )
        }
    }
}

@MainActor
final class AppContainer: ObservableObject {
    let settings: AppSettings
    let playlistStore: PlaylistStore
    let browser: WebBrowserStore

    init() {
        let s = AppSettings()
        let p = PlaylistStore()
        self.settings = s
        self.playlistStore = p
        self.browser = WebBrowserStore(settings: s, playlistStore: p)
    }
}
