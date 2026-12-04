import SwiftUI

private enum KongTab {
    case home
    case radio
    case library
    case menu
}

struct ContentView: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var settings: AppSettings

    @State private var activeTab: KongTab = .home
    @State private var isSearching = false
    @State private var showVolumePopup = false
    @State private var showBlackout = false
    @State private var showShield = false
    @FocusState private var isUrlFocused: Bool

    // YouTube Pure Dark + Gorilla Crimson Palette
    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgMini = Color(red: 33/255, green: 33/255, blue: 33/255)
    private let bgChip = Color(red: 39/255, green: 39/255, blue: 39/255)
    private let bgIcon = Color(red: 28/255, green: 28/255, blue: 28/255)
    private let border = Color(red: 36/255, green: 36/255, blue: 36/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let emeraldBorder = Color(red: 46/255, green: 130/255, blue: 74/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            VStack(spacing: 0) {
                youtubeTopHeader

                if activeTab == .home {
                    youtubeChipBar
                }

                // Keep WKWebView alive in ZStack so music never stops when browsing Library/Menu
                ZStack {
                    LiteWebViewRepresentable(webView: browser.webView)
                        .opacity((activeTab == .home || activeTab == .radio) ? 1 : 0)
                        .allowsHitTesting(activeTab == .home || activeTab == .radio)

                    if activeTab == .library {
                        PlaylistSheetView(
                            browser: browser,
                            playlistStore: playlistStore,
                            settings: settings,
                            onTrackStarted: { activeTab = .home }
                        )
                    }

                    if activeTab == .menu {
                        ToolsSheetView(
                            browser: browser,
                            settings: settings,
                            otaManager: browser.otaManager,
                            leakStore: browser.leakStore,
                            onStartBlackout: { showBlackout = true },
                            onOpenShield: { showShield = true },
                            onReturnHome: { activeTab = .home }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                floatingMiniPlayer
                youtubeBottomTabBar
            }

            // Non-blocking toast notification
            if let toast = browser.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(bgChip.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(crimson.opacity(0.6), lineWidth: 1))
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
                        .padding(.bottom, 126)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if showVolumePopup {
                VerticalVolumeOverlay(browser: browser, settings: settings) {
                    showVolumePopup = false
                }
                .transition(.opacity)
            }

            if showBlackout {
                BlackoutOverlayView(browser: browser) {
                    showBlackout = false
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showShield) {
            AdShieldView(
                browser: browser,
                settings: settings,
                otaManager: browser.otaManager,
                leakStore: browser.leakStore
            )
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top YouTube-Style Header

    private var youtubeTopHeader: some View {
        HStack(spacing: 8) {
            if isSearching {
                Button {
                    isSearching = false
                    isUrlFocused = false
                } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(bgChip)
                        .foregroundColor(.white)
                        .clipShape(Circle())
                }

                TextField("ค้นหาเพลง วิดีโอ หรือวางลิงก์...", text: $browser.urlText)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .keyboardType(.webSearch)
                    .submitLabel(.search)
                    .focused($isUrlFocused)
                    .onSubmit {
                        isSearching = false
                        isUrlFocused = false
                        activeTab = .home
                        browser.navigateSmart(browser.urlText)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(bgChip)
                    .clipShape(Capsule())

                Button {
                    isSearching = false
                    isUrlFocused = false
                    activeTab = .home
                    browser.navigateSmart(browser.urlText)
                } label: {
                    Text("ไป")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(crimson)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            } else {
                // Brand Logo + KONG_TUBE
                Button {
                    activeTab = .home
                    if browser.urlText == "litetune://radio" {
                        browser.navigateSmart("https://music.youtube.com")
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image("BrandLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        Text("KONG_TUBE")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .tracking(-0.3)
                            .foregroundColor(.white)
                    }
                }

                Spacer()

                // Compact 4 YouTube-style header icons
                HStack(spacing: 6) {
                    if browser.canGoBack && (activeTab == .home || activeTab == .radio) {
                        Button { browser.goBack() } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 32, height: 32)
                                .background(bgIcon)
                                .foregroundColor(.white)
                                .clipShape(Circle())
                        }
                    }

                    Button {
                        isSearching = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            isUrlFocused = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(bgIcon)
                            .foregroundColor(.white)
                            .clipShape(Circle())
                    }

                    Button {
                        browser.saveCurrentSong()
                    } label: {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14))
                            .frame(width: 34, height: 34)
                            .background(bgIcon)
                            .foregroundColor(crimson)
                            .clipShape(Circle())
                    }

                    Button {
                        showBlackout = true
                    } label: {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 13))
                            .frame(width: 34, height: 34)
                            .background(bgIcon)
                            .foregroundColor(emeraldFg)
                            .clipShape(Circle())
                    }

                    Button {
                        if !showVolumePopup {
                            let sysVol = AudioSessionManager.shared.currentSystemVolumePercent()
                            if sysVol > 0 { settings.musicVolume = sysVol }
                        }
                        withAnimation(.easeOut(duration: 0.14)) {
                            showVolumePopup.toggle()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 11))
                            Text(settings.isMuted ? "Mute" : "\(settings.musicVolume)%")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 34)
                        .background(settings.isMuted ? crimsonBg : bgIcon)
                        .foregroundColor(settings.isMuted ? crimson : .white)
                        .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.8)
        }
    }

    // MARK: - YouTube-Style Filter & Mode Chip Bar

    private var youtubeChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                sourceChip("YT Music", url: "https://music.youtube.com")
                sourceChip("YouTube", url: "https://m.youtube.com")
                sourceChip("SoundCloud", url: "https://soundcloud.com")

                // Prominent 1-Tap Video HD vs Audio-Only Mode Switch!
                Button {
                    browser.toggleAudioOnly()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: settings.audioOnlyEco ? "headphones" : "play.tv.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(settings.audioOnlyEco ? "Audio-Only" : "Video HD")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(settings.audioOnlyEco ? emeraldBg : crimson)
                    .foregroundColor(settings.audioOnlyEco ? emeraldFg : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(settings.audioOnlyEco ? emeraldBorder : crimson, lineWidth: 1)
                    )
                }

                // Video mode quick buttons (Fullscreen + PiP)
                if !settings.audioOnlyEco {
                    Button {
                        browser.enterFullscreenVideo()
                    } label: {
                        Label("เต็มจอ", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    Button {
                        browser.togglePiP()
                    } label: {
                        Label("PiP", systemImage: "pip.enter")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

                Button {
                    showShield = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: settings.adBlockEnabled ? "shield.lefthalf.filled" : "shield.slash.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(browser.sessionBlockedCount > 0 ? "Shield • \(browser.sessionBlockedCount)" : "Shield")
                            .font(.system(size: 12, weight: .bold))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(settings.adBlockEnabled ? (settings.shieldLevel == "nuclear" ? crimsonBg : emeraldBg) : bgChip)
                    .foregroundColor(settings.adBlockEnabled ? (settings.shieldLevel == "nuclear" ? crimson : emeraldFg) : textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(settings.adBlockEnabled ? (settings.shieldLevel == "nuclear" ? crimson.opacity(0.6) : emeraldBorder) : Color.clear, lineWidth: 1)
                    )
                }

                if let timerBadge = browser.sleepTimerBadge {
                    Button { activeTab = .menu } label: {
                        Text("⏱ \(timerBadge)")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(crimsonBg)
                            .foregroundColor(crimson)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

                if abs(settings.playbackSpeed - 1.0) > 0.01 {
                    Button { activeTab = .menu } label: {
                        Text(String(format: "%.2fx", settings.playbackSpeed))
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(crimsonBg)
                            .foregroundColor(crimson)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.8)
        }
    }

    private func sourceChip(_ label: String, url: String) -> some View {
        let isActive: Bool = {
            if url.contains("music.youtube.com") {
                return browser.currentUrl.localizedCaseInsensitiveContains("music.youtube.com")
            }
            if url.contains("youtube.com") {
                return browser.currentUrl.localizedCaseInsensitiveContains("youtube.com") &&
                       !browser.currentUrl.localizedCaseInsensitiveContains("music.youtube.com")
            }
            return browser.currentUrl.localizedCaseInsensitiveContains(url)
        }()

        return Button {
            browser.navigateSmart(url)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isActive ? Color.white : bgChip)
                .foregroundColor(isActive ? .black : .white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Floating YouTube-Style Mini Player

    private var floatingMiniPlayer: some View {
        VStack(spacing: 0) {
            // Live YouTube Crimson Progress Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.14))
                    Rectangle()
                        .fill(crimson)
                        .frame(width: geo.size.width * CGFloat(browser.playbackProgress))
                        .animation(.linear(duration: 0.4), value: browser.playbackProgress)
                }
            }
            .frame(height: 2.5)

            HStack(spacing: 10) {
                Button {
                    activeTab = .home
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(crimson)
                                .frame(width: 34, height: 34)
                            Image(systemName: settings.audioOnlyEco ? "music.note" : "play.tv.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(browser.nowPlayingTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(settings.audioOnlyEco ? "Audio-Only • Ad-Free" : "Video HD • Ad-Free")
                                .font(.system(size: 11))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 4) {
                    Button { browser.handlePrevTrack() } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 32, height: 34)
                            .foregroundColor(.white)
                    }

                    Button { browser.sendMediaCommand("playpause") } label: {
                        Image(systemName: browser.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Circle())
                    }

                    Button { browser.handleNextTrack() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 32, height: 34)
                            .foregroundColor(.white)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(bgMini)
    }

    // MARK: - 4-Tab YouTube-Style Bottom Bar

    private var youtubeBottomTabBar: some View {
        HStack(spacing: 0) {
            tabBarItem(.home, title: "Home", icon: "house.fill", inactiveIcon: "house") {
                if activeTab == .home {
                    if browser.urlText == "litetune://radio" {
                        browser.navigateSmart("https://music.youtube.com")
                    } else {
                        browser.reload()
                    }
                } else {
                    activeTab = .home
                    if browser.urlText == "litetune://radio" {
                        browser.navigateSmart("https://music.youtube.com")
                    }
                }
            }

            tabBarItem(.radio, title: "Radio", icon: "dot.radiowaves.left.and.right", inactiveIcon: "dot.radiowaves.left.and.right") {
                activeTab = .radio
                if browser.urlText != "litetune://radio" {
                    browser.openRadio()
                }
            }

            tabBarItem(.library, title: "Library", icon: "music.note.list", inactiveIcon: "music.note.list") {
                activeTab = .library
            }

            tabBarItem(.menu, title: "Menu", icon: "slider.horizontal.3", inactiveIcon: "slider.horizontal.3") {
                activeTab = .menu
            }
        }
        .padding(.top, 7)
        .padding(.bottom, 6)
        .background(bgDark)
        .overlay(alignment: .top) {
            Rectangle().fill(border).frame(height: 0.8)
        }
    }

    private func tabBarItem(
        _ tab: KongTab,
        title: String,
        icon: String,
        inactiveIcon: String,
        action: @escaping () -> Void
    ) -> some View {
        let selected = activeTab == tab
        return Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: selected ? icon : inactiveIcon)
                    .font(.system(size: 18, weight: selected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
            }
            .foregroundColor(selected ? .white : textMuted)
            .frame(maxWidth: .infinity)
        }
    }
}
