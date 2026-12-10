import SwiftUI

@main
struct KongTubeApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var library: LibraryStore
    @StateObject private var player: PlayerController

    init() {
        let s = AppSettings()
        let l = LibraryStore()
        let p = PlayerController(settings: s, library: l)
        _settings = StateObject(wrappedValue: s)
        _library = StateObject(wrappedValue: l)
        _player = StateObject(wrappedValue: p)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(player: player, library: library, settings: settings)
                .preferredColorScheme(.dark)
        }
    }
}
