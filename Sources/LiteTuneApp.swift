import SwiftUI

@main
struct LiteTuneApp: App {
    @ObservedObject private var container = AppContainer.shared

    var body: some Scene {
        WindowGroup {
            ContentView(
                player: container.player,
                playlistStore: container.playlistStore,
                historyStore: container.historyStore,
                downloadManager: container.downloadManager,
                settings: container.settings,
                updater: container.updater
            )
        }
    }
}

@MainActor
final class AppContainer: ObservableObject {
    static let shared = AppContainer()

    let settings: AppSettings
    let playlistStore: PlaylistStore
    let historyStore: HistoryStore
    let downloadManager: DownloadManager
    let browser: WebBrowserStore
    let player: NativePlayerController
    let updater: AppUpdater

    init() {
        let s = AppSettings()
        let p = PlaylistStore()
        let h = HistoryStore()
        let dm = DownloadManager()
        let b = WebBrowserStore(settings: s, playlistStore: p, autoLoadInitialUrl: false)
        self.settings = s
        self.playlistStore = p
        self.historyStore = h
        self.downloadManager = dm
        self.browser = b
        self.updater = AppUpdater()
        self.player = NativePlayerController(
            settings: s,
            playlistStore: p,
            historyStore: h,
            browser: b,
            downloadManager: dm
        )
    }
}
