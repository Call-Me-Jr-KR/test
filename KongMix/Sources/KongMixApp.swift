import SwiftUI
import UIKit

@main
struct KongMixApp: App {
    @StateObject private var mixer = KongMixController()
    @StateObject private var library = MixLibraryStore()
    @StateObject private var auth = KongMixAuthService.shared

    var body: some Scene {
        WindowGroup {
            KongMixRootView(mixer: mixer, library: library, auth: auth)
                .preferredColorScheme(.dark)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    mixer.wireLibrary(library)
                    Task { await auth.refreshAuthState() }
                }
        }
    }
}
