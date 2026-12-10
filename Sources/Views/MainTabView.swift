import SwiftUI

private enum AppTab {
    case home
    case playlists
    case dj
    case queue
    case settings
}

struct MainTabView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var settings: AppSettings
    @ObservedObject private var auth = YouTubeAuthService.shared

    @State private var activeTab: AppTab = .home
    @State private var djMixer: DJMixerController? = nil

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgMini = Color(red: 28/255, green: 28/255, blue: 32/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 42/255, green: 42/255, blue: 48/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let emeraldBg = Color(red: 20/255, green: 52/255, blue: 32/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    private var shouldHostWebOffscreen: Bool {
        !player.showPlayerSheet || settings.audioOnlyMode
    }

    var body: some View {
        ZStack {
            // Keep persistent WKWebView mounted at a real 320x180 opaque stage BEHIND bgDark
            // so iOS WebKit NEVER triggers tiny/invisible-video throttling or ABR rebuffering!
            PersistentWebStageView(webView: player.engine.webView, isActiveHost: shouldHostWebOffscreen)
                .frame(width: 320, height: 180)
                .allowsHitTesting(false)

            // Keep DJ Deck A & B WKWebViews mounted behind bgDark once DJ tab is opened
            if let mixer = djMixer {
                DJWebHostView(webView: mixer.deckA.webView)
                    .frame(width: 240, height: 135)
                    .allowsHitTesting(false)
                DJWebHostView(webView: mixer.deckB.webView)
                    .frame(width: 240, height: 135)
                    .allowsHitTesting(false)
            }

            bgDark.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ZStack {
                    HomeView(player: player, library: library, settings: settings, auth: auth)
                        .opacity(activeTab == .home ? 1 : 0)
                        .allowsHitTesting(activeTab == .home)

                    PlaylistView(player: player, library: library)
                        .opacity(activeTab == .playlists ? 1 : 0)
                        .allowsHitTesting(activeTab == .playlists)

                    if let mixer = djMixer {
                        DJMixerView(mixer: mixer, player: player, library: library, auth: auth)
                            .opacity(activeTab == .dj ? 1 : 0)
                            .allowsHitTesting(activeTab == .dj)
                    }

                    QueueView(player: player)
                        .opacity(activeTab == .queue ? 1 : 0)
                        .allowsHitTesting(activeTab == .queue)

                    SettingsView(player: player, settings: settings, auth: auth)
                        .opacity(activeTab == .settings ? 1 : 0)
                        .allowsHitTesting(activeTab == .settings)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if activeTab != .dj {
                    miniPlayerBar
                }
                bottomTabBar
            }

            // Toast notification
            if let toast = player.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(bgChip.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(crimson.opacity(0.6), lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                        .padding(.bottom, 126)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Pure-Black OLED Blackout Overlay (Pocket / Handlebar Lock)
            if player.showBlackoutOverlay {
                OLEDBlackoutView(player: player) {
                    player.showBlackoutOverlay = false
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $player.showPlayerSheet) {
            PlayerSheetView(player: player, library: library, settings: settings)
        }
        .sheet(isPresented: $auth.showLoginSheet) {
            GoogleLoginSheet(auth: auth, player: player)
        }
        .onAppear {
            Task { await auth.refreshAuthState() }
        }
        .onChange(of: activeTab) { tab in
            if tab == .dj && djMixer == nil {
                djMixer = DJMixerController(onDeckPlay: {
                    if player.isPlaying {
                        player.pause()
                    }
                })
            }
        }
        .onChange(of: player.isPlaying) { playing in
            if playing {
                djMixer?.pauseBoth()
            }
        }
    }

    // MARK: - Top Brand Header

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { activeTab = .home } label: {
                HStack(spacing: 8) {
                    Image("BrandLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    Text("KONG_TUBE")
                        .font(.system(size: 16.5, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                }
            }

            Spacer()

            Button {
                if auth.isSignedIn {
                    activeTab = .settings
                } else {
                    auth.showLoginSheet = true
                }
            } label: {
                if auth.isSignedIn {
                    ZStack(alignment: .bottomTrailing) {
                        if let url = URL(string: auth.accountAvatarUrl), !auth.accountAvatarUrl.isEmpty {
                            AsyncImage(url: url) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(emeraldFg)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(emeraldFg, lineWidth: 1.5))
                        } else {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 24))
                                .foregroundColor(emeraldFg)
                                .frame(width: 30, height: 30)
                        }
                        Circle()
                            .fill(emeraldFg)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(bgDark, lineWidth: 1.5))
                    }
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                        Text("เข้าสู่ระบบ")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(bgChip)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(border, lineWidth: 0.8))
                }
            }

            Button {
                settings.audioOnlyMode.toggle()
                player.showToast(settings.audioOnlyMode ? "โหมดฟังเฉพาะเสียง (ประหยัดแบต)" : "โหมดแสดงวิดีโอ")
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: settings.audioOnlyMode ? "headphones" : "play.tv.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(settings.audioOnlyMode ? "ฟังเสียง" : "ดูวิดีโอ")
                        .font(.system(size: 12, weight: .bold))
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(settings.audioOnlyMode ? emeraldBg : crimson)
                .foregroundColor(settings.audioOnlyMode ? emeraldFg : .white)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - Floating Mini Player

    private var miniPlayerBar: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let p = max(0, min(1, player.progress))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.12))
                    Rectangle()
                        .fill(crimson)
                        .frame(width: geo.size.width * CGFloat(p))
                }
            }
            .frame(height: 2.5)

            HStack(spacing: 10) {
                Button {
                    if player.currentTrack != nil {
                        player.showPlayerSheet = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            if let art = player.currentArtwork {
                                Image(uiImage: art)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 42, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            } else {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(crimson)
                                    .frame(width: 42, height: 36)
                                    .overlay(
                                        Image(systemName: "music.note")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundColor(.white)
                                    )
                            }
                            if player.isLoading {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.7)
                                    .frame(width: 42, height: 36)
                                    .background(Color.black.opacity(0.55))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(player.currentTrack?.title ?? "KONG_TUBE")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(miniSubtitle)
                                .font(.system(size: 11))
                                .foregroundColor(player.isLoading ? emeraldFg : textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 4) {
                    Button { player.playPrevious() } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 34, height: 38)
                            .foregroundColor(.white)
                    }
                    .disabled(player.currentTrack == nil)
                    .opacity(player.currentTrack == nil ? 0.35 : 1)

                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 38, height: 38)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Circle())
                    }
                    .disabled(player.currentTrack == nil)
                    .opacity(player.currentTrack == nil ? 0.35 : 1)

                    Button { player.playNext() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 14))
                            .frame(width: 34, height: 38)
                            .foregroundColor(.white)
                    }
                    .disabled(player.currentTrack == nil)
                    .opacity(player.currentTrack == nil ? 0.35 : 1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(bgMini)
    }

    private var miniSubtitle: String {
        guard let cur = player.currentTrack else {
            return "แตะเลือกเพลงจากหน้าแรกเพื่อเริ่มฟัง"
        }
        if player.isLoading { return "กำลังโหลด..." }
        return "\(cur.channel.isEmpty ? "YouTube" : cur.channel) • แตะเพื่อขยาย"
    }

    // MARK: - 5-Tab Bottom Bar

    private var bottomTabBar: some View {
        HStack(spacing: 0) {
            tabBtn(.home, title: "หน้าแรก", icon: "house.fill", inactive: "house")
            tabBtn(.playlists, title: "เพลย์ลิสต์", icon: "music.note.list", inactive: "music.note.list")
            tabBtn(.dj, title: "DJ Mix", icon: "dial.high.fill", inactive: "dial.high")
            tabBtn(.queue, title: "คิวเพลง", icon: "list.bullet.rectangle.portrait.fill", inactive: "list.bullet.rectangle.portrait")
            tabBtn(.settings, title: "ตั้งค่า", icon: "gearshape.fill", inactive: "gearshape")
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(bgDark)
        .overlay(alignment: .top) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    private func tabBtn(_ tab: AppTab, title: String, icon: String, inactive: String) -> some View {
        let selected = activeTab == tab
        return Button { activeTab = tab } label: {
            VStack(spacing: 3) {
                Image(systemName: selected ? icon : inactive)
                    .font(.system(size: 18, weight: selected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .bold : .regular))
            }
            .foregroundColor(selected ? .white : textMuted)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Pure-Black OLED Blackout Overlay (Anti-Accidental-Touch Pocket Mode)

struct OLEDBlackoutView: View {
    @ObservedObject var player: PlayerController
    let onDismiss: () -> Void

    @State private var now = Date()
    private let clockTimer = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 14) {
                Spacer()

                Text(timeString)
                    .font(.system(size: 56, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Color.white.opacity(0.32))

                Text(player.currentTrack?.title ?? "KONG_TUBE")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.30))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 36)

                if let ch = player.currentTrack?.channel, !ch.isEmpty {
                    Text(ch)
                        .font(.system(size: 13))
                        .foregroundColor(Color.white.opacity(0.22))
                }

                Spacer()

                Text("🔒 แตะค้างเพื่อปลดล็อกจอดำ")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.45))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                    .onLongPressGesture(minimumDuration: 0.65) {
                        onDismiss()
                    }
                    .padding(.bottom, 44)
            }
        }
        .onReceive(clockTimer) { t in now = t }
    }

    private var timeString: String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: now)
    }
}
