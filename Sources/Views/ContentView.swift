import SwiftUI

private enum KongTab {
    case home
    case browser
    case radio
    case library
    case menu
}

private enum ActiveSheet: Identifiable, Equatable {
    case nowPlaying
    case downloads(DownloadSource)
    case shield

    var id: String {
        switch self {
        case .nowPlaying: return "nowPlaying"
        case .downloads(let src): return "downloads_\(src.rawValue)"
        case .shield: return "shield"
        }
    }
}

struct ContentView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject var downloadManager: DownloadManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater

    @State private var activeTab: KongTab = .home
    @State private var browserTabVisited = false
    @State private var showVolumePopup = false
    @State private var showBlackout = false
    @State private var activeSheet: ActiveSheet? = nil
    @State private var pendingSheet: ActiveSheet? = nil
    @State private var pendingBlackout = false

    // YouTube Pure Dark + Gorilla Crimson Palette
    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgMini = Color(red: 30/255, green: 30/255, blue: 34/255)
    private let bgChip = Color(red: 39/255, green: 39/255, blue: 42/255)
    private let bgIcon = Color(red: 28/255, green: 28/255, blue: 30/255)
    private let border = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let emeraldBorder = Color(red: 46/255, green: 130/255, blue: 74/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    private func presentSheet(_ target: ActiveSheet) {
        if activeSheet == nil {
            activeSheet = target
        } else if activeSheet != target {
            pendingSheet = target
            activeSheet = nil
        }
    }

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            // Keep WebView fallback alive off-screen when active, full player minimized, and Browser tab hidden
            if player.activeEngine == .webFallback && activeSheet != .nowPlaying && activeTab != .browser {
                LiteWebViewRepresentable(webView: player.browser.webView, isActiveHost: true)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                topBrandHeader

                ZStack {
                    HomeFeedView(
                        player: player,
                        historyStore: historyStore,
                        settings: settings
                    )
                    .opacity(activeTab == .home ? 1 : 0)
                    .allowsHitTesting(activeTab == .home)

                    if browserTabVisited || activeTab == .browser {
                        WebBrowserTabView(
                            player: player,
                            browser: player.browser,
                            downloadManager: downloadManager,
                            settings: settings,
                            isVisibleTab: activeTab == .browser,
                            onOpenDownloads: { presentSheet(.downloads(.browser)) },
                            onOpenShield: { presentSheet(.shield) }
                        )
                        .opacity(activeTab == .browser ? 1 : 0)
                        .allowsHitTesting(activeTab == .browser)
                    }

                    RadioNativeView(player: player)
                        .opacity(activeTab == .radio ? 1 : 0)
                        .allowsHitTesting(activeTab == .radio)

                    PlaylistSheetView(
                        player: player,
                        playlistStore: playlistStore,
                        settings: settings
                    )
                    .opacity(activeTab == .library ? 1 : 0)
                    .allowsHitTesting(activeTab == .library)

                    ToolsSheetView(
                        player: player,
                        settings: settings,
                        otaManager: player.otaManager,
                        leakStore: player.leakStore,
                        downloadManager: downloadManager,
                        updater: updater,
                        onStartBlackout: { showBlackout = true },
                        onOpenShield: { presentSheet(.shield) },
                        onOpenDownloads: { presentSheet(.downloads(.youtube)) },
                        onOpenBrowser: {
                            browserTabVisited = true
                            activeTab = .browser
                        }
                    )
                    .opacity(activeTab == .menu ? 1 : 0)
                    .allowsHitTesting(activeTab == .menu)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                floatingMiniPlayer
                youtubeBottomTabBar
            }

            // Non-blocking toast notification
            if let toast = player.toastMessage {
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
                        .padding(.bottom, 128)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if showVolumePopup {
                VerticalVolumeOverlay(player: player, settings: settings) {
                    showVolumePopup = false
                }
                .transition(.opacity)
            }

            if showBlackout {
                BlackoutOverlayView(player: player) {
                    showBlackout = false
                }
                .transition(.opacity)
            }
        }
        .onChange(of: player.showFullPlayer) { wantOpen in
            if wantOpen {
                presentSheet(.nowPlaying)
            } else if activeSheet == .nowPlaying {
                activeSheet = nil
            }
        }
        .onChange(of: activeTab) { tab in
            if tab == .browser { browserTabVisited = true }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if player.showFullPlayer && pendingSheet != .nowPlaying {
                player.showFullPlayer = false
            }
            if pendingBlackout {
                pendingBlackout = false
                showBlackout = true
                return
            }
            if let next = pendingSheet {
                pendingSheet = nil
                if next == .nowPlaying {
                    player.showFullPlayer = true
                }
                activeSheet = next
            }
        }) { sheet in
            switch sheet {
            case .nowPlaying:
                NowPlayingSheetView(
                    player: player,
                    settings: settings,
                    onStartBlackout: {
                        pendingBlackout = true
                        activeSheet = nil
                    },
                    onOpenShield: {
                        presentSheet(.shield)
                    },
                    onOpenDownloads: {
                        presentSheet(.downloads(.youtube))
                    }
                )
            case .downloads(let initialSrc):
                DownloadsSheetView(
                    player: player,
                    downloadManager: downloadManager,
                    initialSource: initialSrc,
                    onRequestPlayVideo: { item in
                        player.playDownloadedItem(item, openPlayer: false)
                        presentSheet(.nowPlaying)
                    }
                )
            case .shield:
                AdShieldView(
                    player: player,
                    browser: player.browser,
                    settings: settings,
                    otaManager: player.otaManager,
                    leakStore: player.leakStore
                )
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Brand Header

    private var topBrandHeader: some View {
        HStack(spacing: 8) {
            Button {
                activeTab = .home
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
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                // 1-Tap Audio-Only <-> Video HD switch
                Button {
                    player.toggleAudioOnly()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: settings.audioOnlyEco ? "headphones" : "play.tv.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(settings.audioOnlyEco ? "Audio" : "HD")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background(settings.audioOnlyEco ? emeraldBg : crimson)
                    .foregroundColor(settings.audioOnlyEco ? emeraldFg : .white)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(settings.audioOnlyEco ? emeraldBorder : crimson, lineWidth: 1))
                }
                .accessibilityLabel(settings.audioOnlyEco ? "สลับเป็นโหมดวิดีโอ HD" : "สลับเป็นโหมดเสียงล้วน")

                // Quick Downloads Button with active badge
                Button {
                    presentSheet(.downloads((activeTab == .browser) ? .browser : .youtube))
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14))
                            .frame(width: 32, height: 32)
                            .background(bgIcon)
                            .foregroundColor(downloadManager.activeDownloads.isEmpty ? .white : crimson)
                            .clipShape(Circle())

                        if !downloadManager.activeDownloads.isEmpty {
                            Text("\(downloadManager.activeDownloads.count)")
                                .font(.system(size: 8.5, weight: .heavy))
                                .padding(.horizontal, 4)
                                .background(crimson)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                                .offset(x: 3, y: -3)
                        }
                    }
                }
                .accessibilityLabel("ไฟล์ที่ดาวน์โหลด")

                // OLED Blackout quick button
                Button {
                    showBlackout = true
                } label: {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 13))
                        .frame(width: 32, height: 32)
                        .background(bgIcon)
                        .foregroundColor(emeraldFg)
                        .clipShape(Circle())
                }
                .accessibilityLabel("เปิดโหมด OLED Blackout")

                // 1% Fine Volume Slider Button
                Button {
                    if !showVolumePopup && !settings.mixWithGames {
                        settings.musicVolume = AudioSessionManager.shared.currentSystemVolumePercent()
                    }
                    withAnimation(.easeOut(duration: 0.14)) {
                        showVolumePopup.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11))
                        Text(settings.isMuted ? "Mute" : "\(settings.musicVolume)%")
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(settings.isMuted ? crimsonBg : bgIcon)
                    .foregroundColor(settings.isMuted ? crimson : .white)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - Floating YouTube-Style Mini Player

    private var floatingMiniPlayer: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let clampedProgress = player.playbackProgress.isFinite ? max(0, min(1, player.playbackProgress)) : 0
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.14))
                    Rectangle()
                        .fill(crimson)
                        .frame(width: geo.size.width * CGFloat(clampedProgress))
                        .animation(.linear(duration: 0.35), value: clampedProgress)
                }
            }
            .frame(height: 2.5)

            HStack(spacing: 10) {
                Button {
                    if player.sourceKind != .none {
                        player.showFullPlayer = true
                    }
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            if let thumb = player.nowPlayingThumbnailUrl, let url = URL(string: thumb) {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img.resizable().scaledToFill()
                                    default:
                                        miniIconBox
                                    }
                                }
                                .frame(width: 40, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            } else {
                                miniIconBox
                            }

                            if player.isLoadingTrack || player.isBuffering {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.7)
                                    .frame(width: 40, height: 36)
                                    .background(Color.black.opacity(0.55))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(player.nowPlayingTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(player.sourceKind == .none ? "แตะเลือกเพลงจากหน้า Home" : "\(player.engineBadgeText) • \(player.nowPlayingSubtitle)")
                                .font(.system(size: 11))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 4) {
                    Button { player.playPrevious() } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 36, height: 40)
                            .contentShape(Rectangle())
                            .foregroundColor(.white)
                    }
                    .disabled(player.sourceKind == .none)
                    .opacity(player.sourceKind == .none ? 0.35 : 1)
                    .accessibilityLabel("เพลงก่อนหน้า")

                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 38, height: 38)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Circle())
                    }
                    .disabled(player.sourceKind == .none)
                    .opacity(player.sourceKind == .none ? 0.35 : 1)
                    .accessibilityLabel(player.isPlaying ? "หยุดชั่วคราว" : "เล่น")

                    Button { player.playNext() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 36, height: 40)
                            .contentShape(Rectangle())
                            .foregroundColor(.white)
                    }
                    .disabled(player.sourceKind == .none)
                    .opacity(player.sourceKind == .none ? 0.35 : 1)
                    .accessibilityLabel("เพลงถัดไป")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(bgMini)
    }

    private var miniIconBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(crimson)
                .frame(width: 40, height: 36)
            Image(systemName: player.sourceKind == .radio ? "dot.radiowaves.left.and.right" : (settings.audioOnlyEco ? "music.note" : "play.tv.fill"))
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
        }
    }

    // MARK: - 5-Tab Bottom Bar (Home / Browser / Radio / Library / Menu)

    private var youtubeBottomTabBar: some View {
        HStack(spacing: 0) {
            tabBarItem(.home, title: "Home", icon: "house.fill", inactiveIcon: "house") {
                activeTab = .home
            }
            tabBarItem(.browser, title: "Browser", icon: "safari.fill", inactiveIcon: "safari") {
                activeTab = .browser
            }
            tabBarItem(.radio, title: "Radio", icon: "dot.radiowaves.left.and.right", inactiveIcon: "dot.radiowaves.left.and.right") {
                activeTab = .radio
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
            Rectangle().fill(border).frame(height: 0.7)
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
                    .font(.system(size: 17, weight: selected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
            }
            .foregroundColor(selected ? .white : textMuted)
            .frame(maxWidth: .infinity)
        }
    }
}
