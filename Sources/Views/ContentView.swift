import SwiftUI

private enum KongTab {
    case home
    case browser
    case radio
    case library
    case menu
}

struct ContentView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject var downloadManager: DownloadManager
    @ObservedObject var settings: AppSettings

    @State private var activeTab: KongTab = .home
    @State private var showVolumePopup = false
    @State private var showBlackout = false
    @State private var showShield = false
    @State private var showDownloads = false
    @State private var downloadsInitialTab: DownloadSource = .youtube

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

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            // Keep WebView fallback alive off-screen only when active, full player minimized, and not on Browser tab
            if player.activeEngine == .webFallback && !player.showFullPlayer && activeTab != .browser {
                LiteWebViewRepresentable(webView: player.browser.webView)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                topBrandHeader

                ZStack {
                    if activeTab == .home {
                        HomeFeedView(
                            player: player,
                            historyStore: historyStore,
                            settings: settings
                        )
                    } else if activeTab == .browser {
                        WebBrowserTabView(
                            player: player,
                            browser: player.browser,
                            downloadManager: downloadManager,
                            settings: settings,
                            onOpenDownloads: {
                                downloadsInitialTab = .browser
                                showDownloads = true
                            },
                            onOpenShield: { showShield = true }
                        )
                    } else if activeTab == .radio {
                        RadioNativeView(player: player)
                    } else if activeTab == .library {
                        PlaylistSheetView(
                            player: player,
                            playlistStore: playlistStore,
                            settings: settings
                        )
                    } else if activeTab == .menu {
                        ToolsSheetView(
                            player: player,
                            settings: settings,
                            otaManager: player.otaManager,
                            leakStore: player.leakStore,
                            downloadManager: downloadManager,
                            onStartBlackout: { showBlackout = true },
                            onOpenShield: { showShield = true },
                            onOpenDownloads: {
                                downloadsInitialTab = .youtube
                                showDownloads = true
                            },
                            onOpenBrowser: { activeTab = .browser }
                        )
                    }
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
        .sheet(isPresented: $player.showFullPlayer) {
            NowPlayingSheetView(
                player: player,
                settings: settings,
                onStartBlackout: { showBlackout = true },
                onOpenShield: { showShield = true },
                onOpenDownloads: {
                    downloadsInitialTab = .youtube
                    showDownloads = true
                }
            )
        }
        .sheet(isPresented: $showDownloads) {
            DownloadsSheetView(
                player: player,
                downloadManager: downloadManager,
                initialSource: downloadsInitialTab
            )
        }
        .sheet(isPresented: $showShield) {
            AdShieldView(
                browser: player.browser,
                settings: settings,
                otaManager: player.otaManager,
                leakStore: player.leakStore
            )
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
                }
            }

            Spacer()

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

                // Quick Downloads Button with active badge
                Button {
                    downloadsInitialTab = (activeTab == .browser) ? .browser : .youtube
                    showDownloads = true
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

                // 1% Fine Volume Slider Button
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
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.14))
                    Rectangle()
                        .fill(crimson)
                        .frame(width: geo.size.width * CGFloat(player.playbackProgress))
                        .animation(.linear(duration: 0.35), value: player.playbackProgress)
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
                            .frame(width: 30, height: 34)
                            .foregroundColor(.white)
                    }

                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Circle())
                    }

                    Button { player.playNext() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 30, height: 34)
                            .foregroundColor(.white)
                    }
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
