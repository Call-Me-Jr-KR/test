import SwiftUI

@main
struct LiteTuneApp: App {
    @StateObject private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            ContentView(
                player: container.player,
                playlistStore: container.playlistStore,
                historyStore: container.historyStore,
                settings: container.settings
            )
        }
    }
}

@MainActor
final class AppContainer: ObservableObject {
    let settings: AppSettings
    let playlistStore: PlaylistStore
    let historyStore: HistoryStore
    let browser: WebBrowserStore
    let player: NativePlayerController

    init() {
        let s = AppSettings()
        let p = PlaylistStore()
        let h = HistoryStore()
        let b = WebBrowserStore(settings: s, playlistStore: p, autoLoadInitialUrl: false)
        self.settings = s
        self.playlistStore = p
        self.historyStore = h
        self.browser = b
        self.player = NativePlayerController(
            settings: s,
            playlistStore: p,
            historyStore: h,
            browser: b
        )
    }
}
