import SwiftUI

struct NowPlayingSheetView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var settings: AppSettings
    let onStartBlackout: () -> Void
    let onOpenShield: () -> Void
    var onOpenDownloads: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var isDraggingSlider = false
    @State private var dragTime: Double = 0
    @State private var showNativeFullscreen = false

    private let bgDark = Color(red: 13/255, green: 13/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 44/255)
    private let border = Color(red: 48/255, green: 48/255, blue: 56/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 16) {
                    mediaStageView
                    titleAndSaveRow
                    seekBarSection
                    transportControlsRow
                    quickActionsStrip
                    if !player.upNextQueue.isEmpty {
                        upNextSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .background(bgDark.ignoresSafeArea())
        .fullScreenCover(isPresented: $showNativeFullscreen) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                NativeVideoPlayerView(player: player.avPlayer)
                    .ignoresSafeArea()
                Button {
                    showNativeFullscreen = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(16)
                }
            }
        }
        .onAppear {
            if player.requestNativeFullscreen {
                player.requestNativeFullscreen = false
                showNativeFullscreen = true
            }
        }
        .onChange(of: player.requestNativeFullscreen) { requested in
            if requested {
                player.requestNativeFullscreen = false
                showNativeFullscreen = true
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(bgChip)
                    .foregroundColor(.white)
                    .clipShape(Circle())
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(player.engineBadgeText)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(player.activeEngine == .nativeAVPlayer ? emeraldFg : crimson)
                Text("Ad-Free • Background Ready")
                    .font(.system(size: 10))
                    .foregroundColor(textMuted)
            }

            Spacer()

            Button {
                player.toggleAudioOnly()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: settings.audioOnlyEco ? "headphones" : "play.tv.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(settings.audioOnlyEco ? "Audio" : "Video HD")
                        .font(.system(size: 12, weight: .bold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(settings.audioOnlyEco ? emeraldBg : crimson)
                .foregroundColor(settings.audioOnlyEco ? emeraldFg : .white)
                .clipShape(Capsule())
            }

            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    onStartBlackout()
                }
            } label: {
                Image(systemName: "moon.fill")
                    .font(.system(size: 14))
                    .frame(width: 36, height: 36)
                    .background(bgChip)
                    .foregroundColor(emeraldFg)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Media Stage (Native Video HD / Audio Artwork / WebView Fallback)

    private var mediaStageView: some View {
        ZStack {
            if player.activeEngine == .webFallback {
                LiteWebViewRepresentable(webView: player.browser.webView)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(crimson.opacity(0.45), lineWidth: 1))
            } else if (!settings.audioOnlyEco && player.sourceKind == .youtube) || player.isPlayingOfflineVideo {
                NativeVideoPlayerView(player: player.avPlayer)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1))
            } else {
                // Audio-Only / Radio / Local Artwork Stage
                ZStack {
                    if let thumb = player.nowPlayingThumbnailUrl, let url = URL(string: thumb) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                artworkPlaceholder
                            }
                        }
                    } else {
                        artworkPlaceholder
                    }

                    LinearGradient(
                        colors: [Color.black.opacity(0.05), Color.black.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack {
                        Spacer()
                        HStack {
                            Label(
                                player.sourceKind == .radio ? "Radio 24 ชม." :
                                    (player.sourceKind == .localFile ? "Local Audio" : "Audio-Only Eco • 128k AAC"),
                                systemImage: player.sourceKind == .radio ? "dot.radiowaves.left.and.right" : "headphones"
                            )
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.7))
                            .foregroundColor(emeraldFg)
                            .clipShape(Capsule())
                            Spacer()
                        }
                        .padding(12)
                    }
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(crimson.opacity(0.35), lineWidth: 1))
                .shadow(color: crimson.opacity(0.18), radius: 18, y: 6)
            }

            if player.isLoadingTrack || player.isBuffering {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.3)
                    .padding(14)
                    .background(Color.black.opacity(0.65))
                    .clipShape(Circle())
            }
        }
    }

    private var artworkPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [crimsonBg, bgCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: player.sourceKind == .radio ? "dot.radiowaves.left.and.right" : "music.note")
                .font(.system(size: 56, weight: .bold))
                .foregroundColor(crimson.opacity(0.85))
        }
    }

    // MARK: - Title + Save

    private var titleAndSaveRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.nowPlayingTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(player.nowPlayingSubtitle)
                    .font(.system(size: 13))
                    .foregroundColor(textMuted)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                player.saveCurrentTrack()
            } label: {
                Image(systemName: "heart.fill")
                    .font(.system(size: 18))
                    .frame(width: 42, height: 42)
                    .background(crimsonBg)
                    .foregroundColor(crimson)
                    .clipShape(Circle())
            }
        }
    }

    // MARK: - Seek Bar

    private var seekBarSection: some View {
        VStack(spacing: 4) {
            if player.duration > 0 {
                Slider(
                    value: Binding(
                        get: { isDraggingSlider ? dragTime : player.currentTime },
                        set: { newVal in
                            dragTime = newVal
                            if !isDraggingSlider {
                                player.seek(to: newVal)
                            }
                        }
                    ),
                    in: 0...max(1, player.duration),
                    onEditingChanged: { editing in
                        if editing {
                            dragTime = player.currentTime
                            isDraggingSlider = true
                        } else {
                            isDraggingSlider = false
                            player.seek(to: dragTime)
                        }
                    }
                )
                .tint(crimson)

                HStack {
                    Text(formatTime(isDraggingSlider ? dragTime : player.currentTime))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                    Spacer()
                    Text(formatTime(player.duration))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                }
            } else {
                HStack {
                    Circle().fill(crimson).frame(width: 7, height: 7)
                    Text(player.sourceKind == .radio ? "LIVE STREAM" : "กำลังเชื่อมต่อสตรีม...")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(textMuted)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Transport Controls

    private var transportControlsRow: some View {
        HStack(spacing: 22) {
            Button {
                settings.shuffleEnabled.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(settings.shuffleEnabled ? crimson : textMuted)
            }

            Button {
                player.playPrevious()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .frame(width: 68, height: 68)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .clipShape(Circle())
                    .shadow(color: .white.opacity(0.18), radius: 10)
            }

            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            Button {
                settings.repeatPlaylist.toggle()
            } label: {
                Image(systemName: "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(settings.repeatPlaylist ? emeraldFg : textMuted)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Quick Actions

    private var quickActionsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if player.sourceKind == .youtube && player.activeEngine == .nativeAVPlayer {
                    quickChip(title: "เต็มจอ HD", icon: "arrow.up.left.and.arrow.down.right", active: false) {
                        if settings.audioOnlyEco {
                            player.toggleAudioOnly()
                        }
                        showNativeFullscreen = true
                    }

                    quickChip(title: "โหลดเสียง", icon: "arrow.down.circle", active: false) {
                        player.downloadCurrentAudio()
                    }

                    quickChip(title: "โหลด MP4", icon: "film", active: false) {
                        player.downloadCurrentVideo()
                    }
                }

                quickChip(title: "ไฟล์โหลด", icon: "folder.fill", active: false) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        onOpenDownloads?()
                    }
                }

                quickChip(
                    title: settings.mixWithGames ? "GameMix" : "LockCtrl",
                    icon: settings.mixWithGames ? "gamecontroller.fill" : "lock.fill",
                    active: settings.mixWithGames
                ) {
                    player.toggleMixWithGames()
                }

                quickChip(
                    title: String(format: "%.2fx", settings.playbackSpeed),
                    icon: "speedometer",
                    active: abs(settings.playbackSpeed - 1.0) > 0.01
                ) {
                    let nextSpeed: Double = settings.playbackSpeed >= 1.5 ? 1.0 : (settings.playbackSpeed + 0.25)
                    player.setPlaybackSpeed(nextSpeed)
                }

                quickChip(title: "Shield", icon: "shield.lefthalf.filled", active: settings.adBlockEnabled) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        onOpenShield()
                    }
                }
            }
        }
    }

    private func quickChip(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(active ? crimsonBg : bgCard)
            .foregroundColor(active ? crimson : .white)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(active ? crimson.opacity(0.6) : border, lineWidth: 1))
        }
    }

    // MARK: - Up Next Queue

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(player.activeYouTubePlaylistTitle ?? "เพลงถัดไป (UP NEXT)")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.6)
                    .foregroundColor(textMuted)
                    .lineLimit(1)
                Spacer()
                if !player.activeYouTubePlaylistTracks.isEmpty {
                    Button {
                        player.saveActiveYouTubePlaylistToLibrary()
                    } label: {
                        Label("เก็บเข้า Library", systemImage: "tray.and.arrow.down.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(emeraldBg)
                            .foregroundColor(emeraldFg)
                            .clipShape(Capsule())
                    }
                } else {
                    Text("\(player.upNextQueue.count) เพลง")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }

            VStack(spacing: 8) {
                ForEach(player.upNextQueue.prefix(20)) { item in
                    Button {
                        player.upNextQueue.removeAll { $0.id == item.id }
                        let keepQueue = (player.activeYouTubePlaylistTitle != nil)
                        player.playVideo(item, fromPlaylist: false, keepExistingQueue: keepQueue)
                    } label: {
                        HStack(spacing: 10) {
                            AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                default:
                                    Rectangle().fill(bgChip)
                                }
                            }
                            .frame(width: 72, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(item.channel.isEmpty ? item.durationText : "\(item.channel) \(item.durationText.isEmpty ? "" : "• \(item.durationText)")")
                                    .font(.system(size: 11))
                                    .foregroundColor(textMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                                .font(.system(size: 11))
                                .foregroundColor(textMuted)
                        }
                        .padding(8)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
        .padding(.top, 6)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
