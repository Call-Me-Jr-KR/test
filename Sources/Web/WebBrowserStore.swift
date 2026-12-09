import Foundation
import SwiftUI
import WebKit

struct ShieldLogEntry: Identifiable, Equatable {
    let id = UUID()
    let category: String
    let detail: String
    let count: Int
    let time: Date = Date()
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
final class WebBrowserStore: NSObject, ObservableObject {
    let settings: AppSettings
    let playlistStore: PlaylistStore
    let otaManager: OTAManager
    let leakStore: UnblockedAdStore
    let webView: WKWebView

    @Published var urlText: String = ""
    @Published var currentUrl: String = ""
    @Published var pageTitle: String = ""
    @Published var nowPlayingTitle: String = "KONG_TUBE"
    @Published var isPlaying: Bool = false
    @Published var playbackProgress: Double = 0.0
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTrackIndex: Int = -1
    @Published var playlistPlaybackActive: Bool = false
    @Published var toastMessage: String? = nil

    // Sleep Timer state
    @Published var sleepRemainingSeconds: Int? = nil
    @Published var sleepSelectedMinutes: Int? = nil
    @Published var sleepAtEndOfTrack: Bool = false
    private var sleepEndDate: Date? = nil
    private var sleepTimer: Timer? = nil

    // KONG SHIELD Live Telemetry & Webpage Media Sniffer
    @Published var sessionBlockedCount: Int = 0
    @Published var recentShieldLogs: [ShieldLogEntry] = []
    @Published var detectedWebMedia: [DetectedWebMedia] = []

    private var adBlockRuleList: WKContentRuleList?
    private var noImagesRuleList: WKContentRuleList?
    private var ruleCompileGeneration: Int = 0
    private var observations: [NSKeyValueObservation] = []
    private var notificationTokens: [NSObjectProtocol] = []
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var stopKeepAliveTask: Task<Void, Never>? = nil
    private var bgResumeTask: Task<Void, Never>? = nil
    private var playKickstartTask: Task<Void, Never>? = nil
    private var toastTask: Task<Void, Never>? = nil
    private var userRequestedPause: Bool = false

    // Full Safari User-Agents (overridable via OTA config.json)
    private static let defaultDesktopSafariUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let defaultMobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    var desktopSafariUA: String {
        otaManager.loadConfig()?.desktopSafariUA ?? Self.defaultDesktopSafariUA
    }

    var mobileSafariUA: String {
        otaManager.loadConfig()?.mobileSafariUA ?? Self.defaultMobileSafariUA
    }

    var combinedExtraHideSelectors: [String] {
        var list = settings.customHiddenSelectors
        if let otaSel = otaManager.loadConfig()?.extraHideSelectors {
            for s in otaSel where !list.contains(s) {
                list.append(s)
            }
        }
        return list
    }

    var radioFileURL: URL? {
        otaManager.otaRadioIfPresent() ?? Bundle.main.url(forResource: "litetune-radio", withExtension: "html")
    }

    var sleepTimerBadge: String? {
        if sleepAtEndOfTrack { return "จบเพลงนี้" }
        guard let sec = sleepRemainingSeconds, sec > 0 else { return nil }
        let m = sec / 60
        let s = sec % 60
        return String(format: "%d:%02d", m, s)
    }

    var onWebTrackEnded: (() -> Void)? = nil
    var onWebNowPlayingUpdate: ((String, Bool, Double, Double, Double) -> Void)? = nil
    var onWebRemoteCommand: ((String) -> Void)? = nil
    var onWebNavigationError: ((String) -> Void)? = nil
    var onToast: ((String) -> Void)? = nil
    var isWebFallbackActive: Bool = false
    var cleanPlayerMode: Bool = false
    private var lastExplicitPauseAt: Date = .distantPast
    private var lastBackgroundEnteredAt: Date = .distantPast
    private var retriedWithoutBlockerForUrl: String? = nil

    init(settings: AppSettings, playlistStore: PlaylistStore, autoLoadInitialUrl: Bool = false) {
        self.settings = settings
        self.playlistStore = playlistStore
        let ota = OTAManager()
        self.otaManager = ota
        self.leakStore = UnblockedAdStore()

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"

        let ucc = WKUserContentController()
        var initialSelectors = settings.customHiddenSelectors
        if let otaSel = ota.loadConfig()?.extraHideSelectors {
            for s in otaSel where !initialSelectors.contains(s) { initialSelectors.append(s) }
        }
        let script = WKUserScript(
            source: EcoUserScripts.buildInitScript(
                audioOnly: settings.audioOnlyEco,
                adBlock: settings.adBlockEnabled,
                ytDeepPruner: settings.ytDeepPruner,
                antiAdBlockKiller: settings.antiAdBlockKiller,
                trackerShield: settings.trackerShield,
                annoyanceBlocker: settings.annoyanceBlocker,
                hideShorts: settings.hideYouTubeShorts,
                leakDetector: settings.leakDetectorEnabled,
                extraHideSelectors: initialSelectors,
                otaPatchJS: ota.loadPatchJS(),
                volume: settings.musicVolume,
                muted: settings.isMuted,
                speed: settings.playbackSpeed,
                playlistActive: false
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)
        config.userContentController = ucc

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        ucc.add(WeakScriptMessageHandler(target: self), name: "litetune")

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 15/255, green: 15/255, blue: 15/255, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 15/255, green: 15/255, blue: 15/255, alpha: 1)
        webView.allowsBackForwardNavigationGestures = true

        setupKVO()
        setupAppLifecycleObservers()
        compileAndApplyContentBlockers()

        if autoLoadInitialUrl {
            let startUrl = settings.lastUrl.isEmpty ? "https://music.youtube.com" : settings.lastUrl
            navigateSmart(startUrl)
        }
    }

    func stopAndIdle() {
        let wasActive = isWebFallbackActive || isPlaying
        isWebFallbackActive = false
        cleanPlayerMode = false
        userRequestedPause = true
        playKickstartTask?.cancel()
        bgResumeTask?.cancel()

        // CRITICAL: Never touch WKWebView or call webView.load("about:blank") if WebFallback wasn't active,
        // OR while the app is in the background — loading about:blank wakes WebKit's media session
        // and wipes iOS Lock Screen MPNowPlayingInfoCenter to "Not Playing"!
        guard wasActive else { return }
        webView.evaluateJavaScript("window.__ltMedia && window.__ltMedia('pause');", completionHandler: nil)
        if UIApplication.shared.applicationState == .active,
           webView.url?.absoluteString != "about:blank",
           let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }

    func prepareForWebFallback(cleanPlayer: Bool) {
        playKickstartTask?.cancel()
        bgResumeTask?.cancel()
        stopKeepAliveTask?.cancel()
        userRequestedPause = false
        lastExplicitPauseAt = .distantPast
        isPlaying = false
        retriedWithoutBlockerForUrl = nil
        isWebFallbackActive = true
        setCleanPlayerMode(cleanPlayer)
    }

    func setCleanPlayerMode(_ enabled: Bool) {
        let changed = (cleanPlayerMode != enabled)
        cleanPlayerMode = enabled
        if changed {
            reinstallUserScripts()
        }
        let flag = enabled ? "true" : "false"
        webView.evaluateJavaScript("window.__ltSetCleanPlayerMode && window.__ltSetCleanPlayerMode(\(flag));", completionHandler: nil)
    }

    private func setupKVO() {
        observations.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoBack = wv.canGoBack }
        })
        observations.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoForward = wv.canGoForward }
        })
        observations.append(webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.isLoading = wv.isLoading }
        })
        observations.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.pageTitle = wv.title ?? "" }
        })
        observations.append(webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                guard let self, let url = wv.url else { return }
                let str = url.absoluteString
                self.currentUrl = str
                if str == "about:blank" {
                    return
                }
                if url.isFileURL && url.lastPathComponent == "litetune-radio.html" {
                    self.urlText = "litetune://radio"
                    self.settings.lastUrl = "litetune://radio"
                } else {
                    self.urlText = str
                    self.settings.lastUrl = str
                }
            }
        })
    }

    private func setupAppLifecycleObservers() {
        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleAppMovingToBackground()
                }
            }
        )

        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleAppDidEnterBackground()
                }
            }
        )

        notificationTokens.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleAppWillEnterForeground()
                }
            }
        )
    }

    private func handleAppMovingToBackground() {
        // Note: pulling down Control Center also triggers willResignActiveNotification.
        // Only keep audio session alive here; do NOT fire __ltOnAppBackground() until didEnterBackground
        // so pausing from Control Center is never mistaken for an iOS background-transition pause.
        guard (isWebFallbackActive || isPlaying) && !userRequestedPause else { return }
        stopKeepAliveTask?.cancel()
        AudioSessionManager.shared.startBackgroundKeepAlive()
    }

    private func handleAppDidEnterBackground() {
        guard (isWebFallbackActive || isPlaying) && !userRequestedPause else { return }
        lastBackgroundEnteredAt = Date()
        stopKeepAliveTask?.cancel()
        bgResumeTask?.cancel()
        AudioSessionManager.shared.startBackgroundKeepAlive()

        // Hold a short background task window so WebKit doesn't freeze before our auto-resume fires
        endBackgroundTaskIfNeeded()
        let capturedId = UIApplication.shared.beginBackgroundTask(withName: "KONG_TUBE_BG_AUDIO") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundTaskIfNeeded()
            }
        }
        bgTaskId = capturedId

        // Pass forceResume=true since Swift knows user did NOT explicitly pause (defeats pause-before-JS race!)
        webView.evaluateJavaScript("window.__ltOnAppBackground && window.__ltOnAppBackground(true);", completionHandler: nil)

        bgResumeTask = Task { @MainActor [weak self] in
            for delayMs in [200, 600, 1200, 2200] {
                try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                guard let self, !Task.isCancelled, !self.userRequestedPause else { return }
                AudioSessionManager.shared.ensureSessionActive()
                self.webView.evaluateJavaScript("window.__ltResumeIfInterrupted && window.__ltResumeIfInterrupted();", completionHandler: nil)
            }
            guard let self, !Task.isCancelled, self.bgTaskId == capturedId else { return }
            self.endBackgroundTaskIfNeeded()
        }
    }

    private func handleAppWillEnterForeground() {
        bgResumeTask?.cancel()
        endBackgroundTaskIfNeeded()
        if isWebFallbackActive {
            AudioSessionManager.shared.ensureSessionActive()
        }
        webView.evaluateJavaScript("window.__ltOnAppForeground && window.__ltOnAppForeground();", completionHandler: nil)
        if !isPlaying && userRequestedPause && isWebFallbackActive {
            AudioSessionManager.shared.stopBackgroundKeepAlive()
        }
    }

    private func endBackgroundTaskIfNeeded() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }

    private func scheduleStopKeepAliveIfIdle() {
        stopKeepAliveTask?.cancel()
        stopKeepAliveTask = Task { @MainActor [weak self] in
            // 8-second grace period so brief pauses during track transitions never drop background audio
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if !self.isPlaying && self.userRequestedPause {
                AudioSessionManager.shared.stopBackgroundKeepAlive()
            }
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        onToast?(message)
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Content Blockers (KONG SHIELD Native C++ Engine)

    private func compileAndApplyContentBlockers() {
        ruleCompileGeneration += 1
        let gen = ruleCompileGeneration
        let store = WKContentRuleListStore.default()
        let includeTrackers = settings.trackerShield
        let shieldJSON = ContentBlockerRules.buildShieldJSON(
            includeTrackers: includeTrackers,
            customDomains: settings.customBlockedDomains,
            otaRules: otaManager.loadExtraRules()
        )
        store?.compileContentRuleList(
            forIdentifier: ContentBlockerRules.shieldIdentifier,
            encodedContentRuleList: shieldJSON
        ) { [weak self] list, _ in
            if let list {
                Task { @MainActor in
                    guard let self, self.ruleCompileGeneration == gen else { return }
                    self.adBlockRuleList = list
                    self.refreshRuleLists()
                }
            } else {
                // Fallback to built-in rules if an OTA or custom rule fails compilation
                let fallbackJSON = ContentBlockerRules.buildBuiltInShieldJSON(includeTrackers: includeTrackers)
                store?.compileContentRuleList(
                    forIdentifier: ContentBlockerRules.shieldIdentifier,
                    encodedContentRuleList: fallbackJSON
                ) { [weak self] fallbackList, _ in
                    Task { @MainActor in
                        guard let self, self.ruleCompileGeneration == gen else { return }
                        self.adBlockRuleList = fallbackList
                        self.refreshRuleLists()
                    }
                }
            }
        }

        store?.compileContentRuleList(
            forIdentifier: ContentBlockerRules.noImagesIdentifier,
            encodedContentRuleList: ContentBlockerRules.noImagesJSON
        ) { [weak self] list, _ in
            Task { @MainActor in
                guard let self, self.ruleCompileGeneration == gen else { return }
                self.noImagesRuleList = list
                self.refreshRuleLists()
            }
        }
    }

    func reinstallUserScripts() {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        let script = WKUserScript(
            source: EcoUserScripts.buildInitScript(
                audioOnly: settings.audioOnlyEco,
                adBlock: settings.adBlockEnabled,
                ytDeepPruner: settings.ytDeepPruner,
                antiAdBlockKiller: settings.antiAdBlockKiller,
                trackerShield: settings.trackerShield,
                annoyanceBlocker: settings.annoyanceBlocker,
                hideShorts: settings.hideYouTubeShorts,
                leakDetector: settings.leakDetectorEnabled,
                extraHideSelectors: combinedExtraHideSelectors,
                otaPatchJS: "",
                volume: settings.musicVolume,
                muted: settings.isMuted,
                speed: settings.playbackSpeed,
                playlistActive: playlistPlaybackActive,
                cleanPlayerMode: cleanPlayerMode
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)

        // Register OTA hot-patch as an isolated WKUserScript (main frame only) so a syntax error never breaks core script
        let otaJS = otaManager.loadPatchJS().trimmingCharacters(in: .whitespacesAndNewlines)
        if !otaJS.isEmpty {
            let otaScript = WKUserScript(
                source: otaJS,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
            ucc.addUserScript(otaScript)
        }
    }

    func syncOTAAndReload() async {
        let ok = await otaManager.syncFromGitHub()
        guard ok else {
            showToast(otaManager.statusMessage ?? "อัปเดต OTA ไม่สำเร็จ")
            return
        }
        reinstallUserScripts()
        compileAndApplyContentBlockers()
        pushExtraSelectorsToPage()
        applyUserAgent(for: webView.url)
        if urlText == "litetune://radio" {
            openRadio()
        } else {
            webView.reload()
        }
        showToast("อัปเดตสด OTA v\(otaManager.installedVersion) เรียบร้อย!")
    }

    func quickBlockLeak(_ leak: DetectedAdLeak) {
        if !leak.domain.isEmpty {
            guard addCustomBlockedDomain(leak.domain) else { return }
        } else if !leak.selector.isEmpty {
            guard !ContentBlockerRules.isUnsafeHiddenSelector(leak.selector) else {
                showToast("ไม่สามารถซ่อน element หลักของหน้าเว็บได้")
                return
            }
            if !settings.customHiddenSelectors.contains(leak.selector) {
                settings.customHiddenSelectors.append(leak.selector)
            }
            reinstallUserScripts()
            pushExtraSelectorsToPage()
        }
        leakStore.markQuickBlocked(leak.id)
        showToast("บล็อกโฆษณาหลุดนี้ทันทีแล้ว!")
    }

    func pushExtraSelectorsToPage() {
        guard let data = try? JSONSerialization.data(withJSONObject: combinedExtraHideSelectors, options: []),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__ltSetExtraSelectors && window.__ltSetExtraSelectors(\(json));", completionHandler: nil)
    }

    func pushLeakDetectorToPage() {
        reinstallUserScripts()
        let flag = settings.leakDetectorEnabled ? "true" : "false"
        webView.evaluateJavaScript("window.__ltSetLeakDetector && window.__ltSetLeakDetector(\(flag));", completionHandler: nil)
    }

    func applyShieldChanges() {
        reinstallUserScripts()
        compileAndApplyContentBlockers()
        pushShieldConfigToPage()
    }

    func applyShieldPreset(_ level: String) {
        settings.applyShieldPreset(level)
        applyShieldChanges()
        let title = level == "nuclear" ? "NUCLEAR MAX" : (level == "standard" ? "STANDARD" : "AGGRESSIVE")
        showToast("KONG SHIELD: \(title)")
    }

    @discardableResult
    func addCustomBlockedDomain(_ raw: String) -> Bool {
        var cleaned = raw
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/").first.map(String.init) ?? ""
        if cleaned.hasPrefix("*.") { cleaned = String(cleaned.dropFirst(2)) }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !cleaned.isEmpty,
              cleaned.contains("."),
              cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            showToast("รูปแบบโดเมนไม่ถูกต้อง (เช่น ads.example.com)")
            return false
        }
        if ContentBlockerRules.isProtectedDomain(cleaned) {
            showToast("ห้ามบล็อกโดเมนหลัก \(cleaned) เพราะจะทำให้เล่นวิดีโอไม่ได้")
            return false
        }
        if !settings.customBlockedDomains.contains(cleaned) {
            settings.customBlockedDomains.append(cleaned)
            applyShieldChanges()
            showToast("บล็อกโดเมน \(cleaned) แล้ว")
        } else {
            showToast("โดเมน \(cleaned) อยู่ในรายการแล้ว")
        }
        return true
    }

    func removeCustomBlockedDomain(_ domain: String) {
        settings.customBlockedDomains.removeAll { $0 == domain }
        applyShieldChanges()
    }

    func removeCustomHiddenSelector(_ selector: String) {
        settings.customHiddenSelectors.removeAll { $0 == selector }
        reinstallUserScripts()
        pushExtraSelectorsToPage()
        showToast("ลบตัวซ่อนโฆษณาออกแล้ว")
    }

    func resetShieldStats() {
        sessionBlockedCount = 0
        settings.lifetimeBlockedCount = 0
        recentShieldLogs.removeAll()
    }

    func pushShieldConfigToPage() {
        let b = settings.adBlockEnabled ? "true" : "false"
        let p = settings.ytDeepPruner ? "true" : "false"
        let a = settings.antiAdBlockKiller ? "true" : "false"
        let t = settings.trackerShield ? "true" : "false"
        let n = settings.annoyanceBlocker ? "true" : "false"
        let s = settings.hideYouTubeShorts ? "true" : "false"
        webView.evaluateJavaScript(
            "window.__ltUpdateShield && window.__ltUpdateShield(\(b),\(p),\(a),\(t),\(n),\(s));",
            completionHandler: nil
        )
    }

    func refreshRuleLists() {
        let ucc = webView.configuration.userContentController
        ucc.removeAllContentRuleLists()
        if settings.adBlockEnabled, let ad = adBlockRuleList {
            ucc.add(ad)
        }
        if settings.blockImages, let img = noImagesRuleList {
            ucc.add(img)
        }
    }

    // MARK: - User-Agent & Navigation

    func shouldUseDesktop(for url: URL?) -> Bool {
        switch settings.userAgentMode {
        case "desktop":
            return true
        case "mobile":
            return false
        default:
            let host = (url?.host ?? "").lowercased()
            return host == "music.youtube.com" || host.hasSuffix(".music.youtube.com")
        }
    }

    private func applyUserAgent(for url: URL?) {
        webView.customUserAgent = shouldUseDesktop(for: url) ? desktopSafariUA : mobileSafariUA
    }

    func setUserAgentMode(_ mode: String) {
        settings.userAgentMode = mode
        applyUserAgent(for: webView.url)
        webView.reload()
        let label = mode == "desktop" ? "Desktop" : (mode == "mobile" ? "Mobile" : "Auto")
        showToast("Mode: \(label)")
    }

    private static func looksLikeDomain(_ input: String) -> Bool {
        guard !input.contains(" "), input.contains(".") else { return false }
        return input.range(of: "^[a-zA-Z0-9-]+(\\.[a-zA-Z0-9-]+)*\\.[a-zA-Z]{2,}(:[0-9]+)?(/.*)?$", options: .regularExpression) != nil
    }

    func navigateWebBrowser(_ rawInput: String) {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        detectedWebMedia.removeAll()
        if input.lowercased().hasPrefix("http://") || input.lowercased().hasPrefix("https://"),
           let url = URL(string: input) {
            applyUserAgent(for: url)
            webView.load(URLRequest(url: url))
            return
        }

        if Self.looksLikeDomain(input), let url = URL(string: "https://\(input)") {
            applyUserAgent(for: url)
            webView.load(URLRequest(url: url))
            return
        }

        var comps = URLComponents(string: "https://www.google.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: input)]
        if let searchUrl = comps?.url {
            applyUserAgent(for: searchUrl)
            webView.load(URLRequest(url: searchUrl))
        }
    }

    func navigateSmart(_ rawInput: String, resetPlaylist: Bool = true) {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        if resetPlaylist {
            playlistPlaybackActive = false
            pushPlaylistStateToPage()
        }

        if input.caseInsensitiveCompare("litetune://radio") == .orderedSame ||
           input.caseInsensitiveCompare("radio") == .orderedSame {
            openRadio()
            return
        }

        if input.lowercased().hasPrefix("http://") || input.lowercased().hasPrefix("https://"),
           let url = URL(string: input) {
            applyUserAgent(for: url)
            webView.load(URLRequest(url: url))
            return
        }

        if Self.looksLikeDomain(input), let url = URL(string: "https://\(input)") {
            applyUserAgent(for: url)
            webView.load(URLRequest(url: url))
            return
        }

        var comps = URLComponents(string: "https://music.youtube.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: input)]
        if let searchUrl = comps?.url {
            applyUserAgent(for: searchUrl)
            webView.load(URLRequest(url: searchUrl))
        }
    }

    func openRadio() {
        guard let fileURL = radioFileURL else { return }
        webView.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
    }

    func goBack() { if webView.canGoBack { webView.goBack() } }
    func goForward() { if webView.canGoForward { webView.goForward() } }
    func reload() { webView.reload() }

    // MARK: - Sleep Timer

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepSelectedMinutes = minutes
        sleepRemainingSeconds = minutes * 60
        sleepAtEndOfTrack = false
        showToast("ปิดเพลงใน \(minutes) นาที")

        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let rem = self.sleepRemainingSeconds else { return }
                if rem <= 1 {
                    self.triggerSleepStop()
                } else {
                    self.sleepRemainingSeconds = rem - 1
                }
            }
        }
    }

    func setSleepAtEndOfTrack() {
        cancelSleepTimer()
        sleepAtEndOfTrack = true
        showToast("จะหยุดเมื่อจบเพลงนี้")
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepSelectedMinutes = nil
        sleepRemainingSeconds = nil
        sleepAtEndOfTrack = false
    }

    private func triggerSleepStop() {
        cancelSleepTimer()
        playlistPlaybackActive = false
        pushPlaylistStateToPage()
        sendMediaCommand("pause")
        showToast("หมดเวลา — หยุดเพลงแล้ว")
    }

    // MARK: - Clean Cache, Speed, PiP, Eco & Audio Toggles

    func cleanCache() {
        let cacheTypes: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache
        ]
        WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) { [weak self] in
            URLCache.shared.removeAllCachedResponses()
            Task { @MainActor in
                self?.showToast("ล้างแคช & คืน RAM แล้ว!")
            }
        }
    }

    func setPlaybackSpeed(_ rate: Double) {
        let clamped = max(0.5, min(2.0, (rate * 20).rounded() / 20))
        settings.playbackSpeed = clamped
        let formatted = String(format: "%.2f", clamped)
        webView.evaluateJavaScript("window.__ltSetSpeed && window.__ltSetSpeed(\(formatted));", completionHandler: nil)
    }

    func togglePiP() {
        if settings.audioOnlyEco {
            // Briefly disable audio-only video opacity hiding so PiP renders cleanly
            settings.audioOnlyEco = false
            pushEcoConfigToPage()
        }
        webView.evaluateJavaScript("window.__ltTogglePiP && window.__ltTogglePiP();") { [weak self] result, _ in
            Task { @MainActor in
                if let ok = result as? Bool, ok {
                    self?.showToast("สลับโหมดจอลอย PiP")
                } else {
                    self?.showToast("ไม่พบวิดีโอสำหรับ PiP ในหน้านี้")
                }
            }
        }
    }

    func toggleAudioOnly() {
        settings.audioOnlyEco.toggle()
        pushEcoConfigToPage()
        showToast(settings.audioOnlyEco ? "โหมด Audio-Only (ประหยัดแบต)" : "โหมดวิดีโอ HD (ไม่มีโฆษณา)")
    }

    func enterFullscreenVideo() {
        if settings.audioOnlyEco {
            settings.audioOnlyEco = false
            pushEcoConfigToPage()
        }
        webView.evaluateJavaScript("window.__ltEnterFullscreen && window.__ltEnterFullscreen();") { [weak self] result, _ in
            Task { @MainActor in
                if let ok = result as? Bool, !ok {
                    self?.showToast("เปิดวิดีโอก่อนเพื่อขยายเต็มจอ")
                }
            }
        }
    }

    func toggleAdBlock() {
        settings.adBlockEnabled.toggle()
        reinstallUserScripts()
        refreshRuleLists()
        pushShieldConfigToPage()
    }

    func toggleBlockImages() {
        settings.blockImages.toggle()
        refreshRuleLists()
        webView.reload()
    }

    func toggleMixWithGames() {
        settings.mixWithGames.toggle()
        AudioSessionManager.shared.configure(mixWithGames: settings.mixWithGames)
    }

    func syncVolumeToPage(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        webView.evaluateJavaScript("window.__ltSetVolume && window.__ltSetVolume(\(clamped));", completionHandler: nil)
    }

    func syncMuteStateToPage() {
        pushMuteToPage()
    }

    func setVolumeExact(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        settings.musicVolume = clamped
        if clamped > 0 && settings.isMuted {
            settings.isMuted = false
            pushMuteToPage()
        }
        AudioSessionManager.shared.setFineSystemVolume(percent: clamped)
        syncVolumeToPage(clamped)
    }

    func toggleMute() {
        settings.isMuted.toggle()
        pushMuteToPage()
    }

    func pushEcoConfigToPage() {
        let a = settings.audioOnlyEco ? "true" : "false"
        let b = settings.adBlockEnabled ? "true" : "false"
        webView.evaluateJavaScript("window.__ltUpdate && window.__ltUpdate(\(a), \(b));", completionHandler: nil)
    }

    private func pushMuteToPage() {
        let m = settings.isMuted ? "true" : "false"
        webView.evaluateJavaScript("window.__ltSetMuted && window.__ltSetMuted(\(m));", completionHandler: nil)
    }

    private func pushSpeedToPage() {
        let s = String(format: "%.2f", settings.playbackSpeed)
        webView.evaluateJavaScript("window.__ltSetSpeed && window.__ltSetSpeed(\(s));", completionHandler: nil)
    }

    private func pushPlaylistStateToPage() {
        let flag = playlistPlaybackActive ? "true" : "false"
        webView.evaluateJavaScript("window.__ltSetPlaylistActive && window.__ltSetPlaylistActive(\(flag));", completionHandler: nil)
    }

    func sendMediaCommand(_ cmd: String) {
        let allowedCommands: Set<String> = ["play", "pause", "playpause", "next", "prev"]
        guard allowedCommands.contains(cmd) else { return }
        if cmd == "pause" {
            userRequestedPause = true
            lastExplicitPauseAt = Date()
            stopKeepAliveTask?.cancel()
            AudioSessionManager.shared.stopBackgroundKeepAlive()
        } else if cmd == "play" {
            userRequestedPause = false
            lastExplicitPauseAt = .distantPast
            stopKeepAliveTask?.cancel()
            AudioSessionManager.shared.startBackgroundKeepAlive()
        } else if cmd == "playpause" {
            if isPlaying {
                userRequestedPause = true
                lastExplicitPauseAt = Date()
                stopKeepAliveTask?.cancel()
                AudioSessionManager.shared.stopBackgroundKeepAlive()
            } else {
                userRequestedPause = false
                lastExplicitPauseAt = .distantPast
                stopKeepAliveTask?.cancel()
                AudioSessionManager.shared.startBackgroundKeepAlive()
            }
        }
        webView.evaluateJavaScript("window.__ltMedia && window.__ltMedia('\(cmd)');", completionHandler: nil)
    }

    func seekTo(seconds: Double) {
        let clamped = max(0, seconds)
        let formatted = String(format: "%.2f", clamped)
        webView.evaluateJavaScript("window.__ltSeek && window.__ltSeek(\(formatted));", completionHandler: nil)
    }

    // MARK: - Playlist Control

    func saveCurrentSong() {
        let url = (urlText == "litetune://radio") ? "litetune://radio" : (webView.url?.absoluteString ?? currentUrl)
        guard !url.isEmpty else { return }
        let title = nowPlayingTitle.isEmpty || nowPlayingTitle == "KONG_TUBE" || nowPlayingTitle == "LiteTune"
            ? (webView.title ?? url)
            : nowPlayingTitle
        let added = playlistStore.addTrack(title: title, url: url)
        showToast(added ? "บันทึกแล้ว!" : "มีในลิสต์แล้ว")
    }

    func removePlaylistTracks(at offsets: IndexSet) {
        let tracks = playlistStore.activePlaylist.tracks
        let currentId: UUID? = (currentTrackIndex >= 0 && currentTrackIndex < tracks.count)
            ? tracks[currentTrackIndex].id
            : nil
        playlistStore.removeTracks(at: offsets)
        syncCurrentTrackIndex(for: currentId)
    }

    func movePlaylistTracks(from source: IndexSet, to destination: Int) {
        let tracks = playlistStore.activePlaylist.tracks
        let currentId: UUID? = (currentTrackIndex >= 0 && currentTrackIndex < tracks.count)
            ? tracks[currentTrackIndex].id
            : nil
        playlistStore.moveTracks(from: source, to: destination)
        syncCurrentTrackIndex(for: currentId)
    }

    private func syncCurrentTrackIndex(for trackId: UUID?) {
        guard let trackId else { return }
        let updated = playlistStore.activePlaylist.tracks
        if let newIdx = updated.firstIndex(where: { $0.id == trackId }) {
            currentTrackIndex = newIdx
        } else {
            currentTrackIndex = -1
            playlistPlaybackActive = false
            pushPlaylistStateToPage()
        }
    }

    func startPlaylistFrom(index: Int) {
        let tracks = playlistStore.activePlaylist.tracks
        guard !tracks.isEmpty else { return }
        let idx = max(0, min(tracks.count - 1, index))
        currentTrackIndex = idx
        playlistPlaybackActive = true
        userRequestedPause = false
        stopKeepAliveTask?.cancel()
        AudioSessionManager.shared.startBackgroundKeepAlive()
        pushPlaylistStateToPage()
        navigateSmart(tracks[idx].url, resetPlaylist: false)
    }

    func handleNextTrack() {
        let tracks = playlistStore.activePlaylist.tracks
        if playlistPlaybackActive && !tracks.isEmpty {
            let nextIdx: Int
            if settings.shuffleEnabled && tracks.count > 1 {
                var r = Int.random(in: 0..<tracks.count)
                while r == currentTrackIndex {
                    r = Int.random(in: 0..<tracks.count)
                }
                nextIdx = r
            } else {
                let candidate = currentTrackIndex + 1
                if candidate >= tracks.count {
                    guard settings.repeatPlaylist else { return }
                    nextIdx = 0
                } else {
                    nextIdx = candidate
                }
            }
            startPlaylistFrom(index: nextIdx)
            return
        }
        sendMediaCommand("next")
    }

    func handlePrevTrack() {
        let tracks = playlistStore.activePlaylist.tracks
        if playlistPlaybackActive && !tracks.isEmpty {
            var prevIdx = currentTrackIndex - 1
            if prevIdx < 0 {
                prevIdx = settings.repeatPlaylist ? tracks.count - 1 : 0
            }
            startPlaylistFrom(index: prevIdx)
            return
        }
        sendMediaCommand("prev")
    }
}

// MARK: - Delegates

extension WebBrowserStore: WKScriptMessageHandler {
    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }

        Task { @MainActor in
            if type == "nowPlaying" {
                let title = (dict["title"] as? String) ?? ""
                let playing = (dict["playing"] as? Bool) ?? false
                let progress = (dict["progress"] as? Double) ?? 0.0
                let duration = (dict["duration"] as? Double) ?? 0.0
                let currentTime = (dict["currentTime"] as? Double) ?? 0.0
                let userPaused = (dict["userPaused"] as? Bool) ?? false
                let safeProgress = progress.isFinite ? max(0.0, min(1.0, progress)) : 0.0
                self.nowPlayingTitle = title.isEmpty ? "KONG_TUBE" : title
                self.isPlaying = playing
                self.playbackProgress = safeProgress
                if self.isWebFallbackActive {
                    let recentlyPaused = self.userRequestedPause && Date().timeIntervalSince(self.lastExplicitPauseAt) < 1.0
                    if playing && recentlyPaused {
                        self.webView.evaluateJavaScript("window.__ltMedia && window.__ltMedia('pause');", completionHandler: nil)
                        return
                    }
                    if playing {
                        self.userRequestedPause = false
                        self.stopKeepAliveTask?.cancel()
                        AudioSessionManager.shared.startBackgroundKeepAlive()
                    } else if userPaused {
                        let inBgTransition = Date().timeIntervalSince(self.lastBackgroundEnteredAt) < 3.0
                        if !inBgTransition || self.userRequestedPause {
                            self.userRequestedPause = true
                            self.stopKeepAliveTask?.cancel()
                            AudioSessionManager.shared.stopBackgroundKeepAlive()
                        }
                    }
                    self.onWebNowPlayingUpdate?(self.nowPlayingTitle, playing, safeProgress, duration, currentTime)
                }
            } else if type == "shieldEvent" {
                let category = (dict["category"] as? String) ?? "AD"
                let detail = (dict["detail"] as? String) ?? "Blocked ad"
                let count = max(1, (dict["count"] as? Int) ?? 1)
                self.sessionBlockedCount += count
                self.settings.lifetimeBlockedCount += count
                self.recentShieldLogs.insert(ShieldLogEntry(category: category, detail: detail, count: count), at: 0)
                if self.recentShieldLogs.count > 40 {
                    self.recentShieldLogs.removeLast(self.recentShieldLogs.count - 40)
                }
            } else if type == "adLeak" {
                let kind = (dict["kind"] as? String) ?? "DOM-AD"
                let pageHost = (dict["pageHost"] as? String) ?? ""
                let pageUrl = (dict["pageUrl"] as? String) ?? ""
                let selector = (dict["selector"] as? String) ?? ""
                let domain = (dict["domain"] as? String) ?? ""
                let sample = (dict["sampleText"] as? String) ?? ""
                self.leakStore.recordLeak(
                    kind: kind,
                    pageHost: pageHost,
                    pageUrl: pageUrl,
                    selector: selector,
                    domain: domain,
                    sampleText: sample
                )
            } else if type == "mediaDetected" {
                let url = (dict["url"] as? String) ?? ""
                guard !url.isEmpty else { return }
                let ext = (dict["ext"] as? String) ?? "MP4"
                let isHLS = (dict["isHLS"] as? Bool) ?? false
                let title = (dict["title"] as? String) ?? "Web Video"
                let pageUrl = (dict["pageUrl"] as? String) ?? self.currentUrl
                if !self.detectedWebMedia.contains(where: { $0.url == url }) {
                    self.detectedWebMedia.insert(
                        DetectedWebMedia(
                            id: url,
                            url: url,
                            title: title.isEmpty ? "Web Video" : title,
                            ext: ext,
                            isHLS: isHLS,
                            pageUrl: pageUrl
                        ),
                        at: 0
                    )
                    if self.detectedWebMedia.count > 25 {
                        self.detectedWebMedia.removeLast(self.detectedWebMedia.count - 25)
                    }
                }
            } else if type == "remoteCommand" {
                let cmd = (dict["command"] as? String) ?? ""
                if !cmd.isEmpty {
                    self.onWebRemoteCommand?(cmd)
                }
            } else if type == "trackEnded" {
                if self.isWebFallbackActive {
                    if let handler = self.onWebTrackEnded {
                        handler()
                    } else if self.sleepAtEndOfTrack {
                        self.triggerSleepStop()
                    } else if self.playlistPlaybackActive {
                        self.handleNextTrack()
                    }
                }
            }
        }
    }
}

extension WebBrowserStore: WKNavigationDelegate {
    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        if navigationAction.targetFrame?.isMainFrame == true {
            let url = navigationAction.request.url
            let mode = UserDefaults.standard.string(forKey: "lt_uaMode") ?? "auto"
            let host = (url?.host ?? "").lowercased()
            let useDesktop: Bool
            switch mode {
            case "desktop": useDesktop = true
            case "mobile": useDesktop = false
            default: useDesktop = (host == "music.youtube.com" || host.hasSuffix(".music.youtube.com"))
            }

            preferences.preferredContentMode = useDesktop ? .desktop : .mobile
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    let targetUA = useDesktop ? self.desktopSafariUA : self.mobileSafariUA
                    if webView.customUserAgent != targetUA {
                        webView.customUserAgent = targetUA
                    }
                }
            } else {
                Task { @MainActor in
                    let targetUA = useDesktop ? self.desktopSafariUA : self.mobileSafariUA
                    if webView.customUserAgent != targetUA {
                        webView.customUserAgent = targetUA
                    }
                }
            }
        }
        decisionHandler(.allow, preferences)
    }

    nonisolated func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor in
            self.playKickstartTask?.cancel()
            self.detectedWebMedia.removeAll()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.pageTitle = webView.title ?? ""
            let isBg = UIApplication.shared.applicationState == .background
            if isBg {
                let forceResume = !self.userRequestedPause ? "true" : "false"
                self.webView.evaluateJavaScript("window.__ltOnAppBackground && window.__ltOnAppBackground(\(forceResume));", completionHandler: nil)
            } else {
                self.webView.evaluateJavaScript("window.__ltOnAppForeground && window.__ltOnAppForeground();", completionHandler: nil)
            }
            self.pushEcoConfigToPage()
            self.pushShieldConfigToPage()
            self.pushExtraSelectorsToPage()
            self.pushLeakDetectorToPage()
            self.pushMuteToPage()
            self.pushSpeedToPage()
            self.pushPlaylistStateToPage()
            self.setCleanPlayerMode(self.cleanPlayerMode)

            // When a new track finishes loading in Web Fallback (foreground OR locked screen),
            // actively kickstart playback so the video starts immediately without hanging on black screen.
            if self.isWebFallbackActive && !self.userRequestedPause {
                AudioSessionManager.shared.startBackgroundKeepAlive()
                self.playKickstartTask?.cancel()
                self.playKickstartTask = Task { @MainActor [weak self] in
                    for delayMs in [250, 800, 1600, 3000] {
                        try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                        guard let self, !Task.isCancelled, self.isWebFallbackActive, !self.userRequestedPause else { return }
                        if !self.isPlaying {
                            self.webView.evaluateJavaScript("window.__ltMedia && window.__ltMedia('play');", completionHandler: nil)
                        }
                    }
                }
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        Task { @MainActor in
            let failedUrl = webView.url?.absoluteString ?? self.currentUrl
            // WKErrorDomain code 104 = Frame load interrupted by Content Blocker -> recover automatically on YouTube!
            if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 104 && self.retriedWithoutBlockerForUrl != failedUrl {
                self.retriedWithoutBlockerForUrl = failedUrl
                self.webView.configuration.userContentController.removeAllContentRuleLists()
                if let url = URL(string: failedUrl), failedUrl.hasPrefix("http") {
                    self.webView.load(URLRequest(url: url))
                    return
                }
            }
            if self.isWebFallbackActive {
                self.onWebNavigationError?(error.localizedDescription)
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        Task { @MainActor in
            if self.isWebFallbackActive {
                self.onWebNavigationError?(error.localizedDescription)
            }
        }
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in
            if self.isWebFallbackActive {
                webView.reload()
            }
        }
    }
}

extension WebBrowserStore: WKUIDelegate {
    nonisolated func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil,
              navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let host = (url.host ?? "").lowercased()
        let adPopupHints = ["doubleclick.net", "googlesyndication", "popads", "popcash", "propellerads", "exoclick", "adsterra", "taboola", "outbrain"]
        Task { @MainActor in
            if self.settings.adBlockEnabled && self.settings.annoyanceBlocker && adPopupHints.contains(where: { host.contains($0) }) {
                self.sessionBlockedCount += 1
                return
            }
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

final class WebViewHostContainer: UIView {
    weak var hostedWebView: WKWebView?

    override func layoutSubviews() {
        super.layoutSubviews()
        if let wv = hostedWebView, wv.superview === self, wv.frame != bounds {
            wv.frame = bounds
        }
    }
}

struct LiteWebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView
    var isActiveHost: Bool = true

    func makeUIView(context: Context) -> WebViewHostContainer {
        let container = WebViewHostContainer()
        container.backgroundColor = .clear
        container.clipsToBounds = true
        if isActiveHost {
            attachWebView(to: container)
        }
        return container
    }

    func updateUIView(_ uiView: WebViewHostContainer, context: Context) {
        // CRITICAL: Only attach when this representable is the active visible host!
        // Prevents a hidden opacity(0) Browser tab from stealing webView out of NowPlayingSheetView.
        if isActiveHost {
            if webView.superview !== uiView {
                attachWebView(to: uiView)
            } else if uiView.bounds.width > 0 && uiView.bounds.height > 0 && webView.frame != uiView.bounds {
                webView.frame = uiView.bounds
            }
        }
    }

    private func attachWebView(to container: WebViewHostContainer) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.hostedWebView = webView
        container.addSubview(webView)
    }
}
