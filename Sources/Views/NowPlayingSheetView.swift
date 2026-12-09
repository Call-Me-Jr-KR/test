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
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()
                NativeVideoPlayerView(player: player.avPlayer, controller: player)
                    .ignoresSafeArea()
                Button {
                    showNativeFullscreen = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(16)
                }
                .accessibilityLabel("ปิดโหมดเต็มจอ")
            }
        }
        .onAppear {
            if player.requestNativeFullscreen {
                player.requestNativeFullscreen = false
                if player.activeEngine == .nativeAVPlayer {
                    showNativeFullscreen = true
                }
            }
        }
        .onChange(of: player.requestNativeFullscreen) { requested in
            if requested {
                player.requestNativeFullscreen = false
                if player.activeEngine == .nativeAVPlayer {
                    showNativeFullscreen = true
                }
            }
        }
        .onChange(of: player.currentTrackUrl) { _ in
            isDraggingSlider = false
            dragTime = 0
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Bar (Clean & Friendly)

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(bgChip)
                    .foregroundColor(.white)
                    .clipShape(Circle())
            }
            .accessibilityLabel("ย่อหน้าเล่นเพลง")

            VStack(alignment: .leading, spacing: 2) {
                Text(player.engineBadgeText)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(player.activeEngine == .nativeAVPlayer ? emeraldFg : crimson)
                Text("ไร้โฆษณา • ปิดจอฟังต่อได้")
                    .font(.system(size: 10.5))
                    .foregroundColor(textMuted)
            }

            Spacer()

            if player.sourceKind == .youtube {
                Button {
                    player.toggleAudioOnly()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: settings.audioOnlyEco ? "headphones" : "play.tv.fill")
                            .font(.system(size: 11.5, weight: .bold))
                        Text(settings.audioOnlyEco ? "ฟังเสียง" : "ดูวิดีโอ")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(settings.audioOnlyEco ? emeraldBg : crimson)
                    .foregroundColor(settings.audioOnlyEco ? emeraldFg : .white)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Media Stage (Native Video HD / Audio Artwork / WebView Fallback)

    private var mediaStageView: some View {
        ZStack {
            if player.activeEngine == .webFallback {
                LiteWebViewRepresentable(webView: player.browser.webView, isActiveHost: true)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(crimson.opacity(0.45), lineWidth: 1))
            } else if (!settings.audioOnlyEco && player.sourceKind == .youtube) || player.isPlayingOfflineVideo {
                if showNativeFullscreen {
                    // Unmount inline AVPlayerViewController while fullScreenCover holds the player
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.black)
                        .frame(height: 230)
                        .overlay(
                            Label("กำลังเล่นในโหมดเต็มจอ HD", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textMuted)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1))
                } else {
                    NativeVideoPlayerView(player: player.avPlayer, controller: player)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1))
                }
            } else {
                // Audio-Only / Radio / Local Artwork Stage (constrained horizontally so 16:9 never overflows!)
                Color.clear
                    .frame(height: 230)
                    .overlay {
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
                    }
                    .overlay {
                        LinearGradient(
                            colors: [Color.black.opacity(0.05), Color.black.opacity(0.55)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        Label(
                            player.sourceKind == .radio ? "วิทยุออนไลน์ 24 ชม." :
                                (player.sourceKind == .localFile ? "ไฟล์เพลงออฟไลน์" : "โหมดฟังเฉพาะเสียง • ประหยัดแบต"),
                            systemImage: player.sourceKind == .radio ? "dot.radiowaves.left.and.right" : "headphones"
                        )
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.7))
                        .foregroundColor(emeraldFg)
                        .clipShape(Capsule())
                        .padding(12)
                    }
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
            if player.sourceKind != .localFile {
                Button {
                    player.saveCurrentTrack()
                } label: {
                    Image(systemName: player.isCurrentTrackSaved ? "heart.fill" : "heart")
                        .font(.system(size: 18))
                        .frame(width: 44, height: 44)
                        .background(crimsonBg)
                        .foregroundColor(crimson)
                        .clipShape(Circle())
                }
                .accessibilityLabel(player.isCurrentTrackSaved ? "บันทึกไว้ในเพลย์ลิสต์แล้ว" : "บันทึกเข้าเพลย์ลิสต์")
            }
        }
    }

    // MARK: - Seek Bar

    private var seekBarSection: some View {
        let isLiveNow = (player.sourceKind == .radio) || (player.currentVideo?.isLive ?? false) || (player.currentStream?.isLive ?? false)
        let validDuration = player.duration.isFinite && player.duration > 0 && !isLiveNow
        let maxDur = validDuration ? player.duration : 1.0
        let safeCurrent = player.currentTime.isFinite ? max(0, min(maxDur, player.currentTime)) : 0

        return VStack(spacing: 4) {
            if validDuration {
                Slider(
                    value: Binding(
                        get: { isDraggingSlider ? max(0, min(maxDur, dragTime)) : safeCurrent },
                        set: { newVal in
                            dragTime = max(0, min(maxDur, newVal))
                        }
                    ),
                    in: 0...maxDur,
                    onEditingChanged: { editing in
                        if editing {
                            dragTime = safeCurrent
                            isDraggingSlider = true
                        } else {
                            let target = dragTime
                            isDraggingSlider = false
                            player.seek(to: target)
                        }
                    }
                )
                .tint(crimson)

                HStack {
                    Text(formatTime(isDraggingSlider ? dragTime : safeCurrent))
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
                HStack(spacing: 8) {
                    Circle().fill(crimson).frame(width: 7, height: 7)
                    Text(isLiveNow ? "LIVE STREAM" : (player.streamStatusDetail.isEmpty ? "กำลังเชื่อมต่อสตรีม..." : player.streamStatusDetail))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(textMuted)
                        .lineLimit(2)
                    Spacer()
                    if !isLiveNow && player.sourceKind != .none {
                        Button {
                            player.retryCurrentPlayback()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 10, weight: .bold))
                                Text("ลองใหม่")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        }
                    }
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

    // MARK: - Clean 4-Action Bar (Download / Sleep Timer / Speed / More)

    private var quickActionsStrip: some View {
        HStack(spacing: 8) {
            // 1. Download Menu (or Offline Files shortcut)
            if player.sourceKind == .youtube {
                Menu {
                    Button {
                        player.downloadCurrentAudio()
                    } label: {
                        Label("ดาวน์โหลดเฉพาะเสียง (M4A)", systemImage: "music.note")
                    }
                    Button {
                        player.downloadCurrentVideo()
                    } label: {
                        Label("ดาวน์โหลดวิดีโอ (MP4)", systemImage: "film")
                    }
                    Divider()
                    Button {
                        onOpenDownloads?()
                    } label: {
                        Label("ดูไฟล์ที่ดาวน์โหลดไว้", systemImage: "folder.fill")
                    }
                } label: {
                    actionPillLabel(title: "ดาวน์โหลด", icon: "arrow.down.circle.fill", active: false)
                }
            } else {
                Button {
                    onOpenDownloads?()
                } label: {
                    actionPillLabel(title: "ไฟล์โหลด", icon: "folder.fill", active: false)
                }
            }

            // 2. Sleep Timer Menu
            Menu {
                Button { player.cancelSleepTimer() } label: {
                    Label("ปิดตัวตั้งเวลา", systemImage: player.sleepTimerBadge == nil ? "checkmark" : "timer")
                }
                Button { player.setSleepAtEndOfTrack() } label: {
                    Label("หยุดเมื่อจบเพลงนี้", systemImage: player.sleepAtEndOfTrack ? "checkmark" : "stop.circle")
                }
                Divider()
                ForEach([15, 30, 45, 60], id: \.self) { mins in
                    Button { player.setSleepTimer(minutes: mins) } label: {
                        Label("\(mins) นาที", systemImage: player.sleepSelectedMinutes == mins ? "checkmark" : "clock")
                    }
                }
            } label: {
                actionPillLabel(
                    title: player.sleepTimerBadge ?? "ตั้งเวลาปิด",
                    icon: "timer",
                    active: player.sleepTimerBadge != nil
                )
            }

            // 3. Speed Menu (non-radio)
            if player.sourceKind != .radio {
                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                        Button {
                            player.setPlaybackSpeed(rate)
                        } label: {
                            let label = String(format: "%.2fx", rate)
                            let isCur = abs(settings.playbackSpeed - rate) < 0.03
                            Label(rate == 1.0 ? "ปกติ (1.0x)" : label, systemImage: isCur ? "checkmark" : "speedometer")
                        }
                    }
                } label: {
                    actionPillLabel(
                        title: abs(settings.playbackSpeed - 1.0) < 0.01 ? "ความเร็ว" : String(format: "%.2fx", settings.playbackSpeed),
                        icon: "speedometer",
                        active: abs(settings.playbackSpeed - 1.0) > 0.01
                    )
                }
            }

            // 4. More Menu (OLED Blackout, Fullscreen HD, Play with Games, AdBlock)
            Menu {
                if player.canUseVideoPresentation {
                    Button {
                        if settings.audioOnlyEco && player.sourceKind == .youtube {
                            player.toggleAudioOnly()
                        }
                        if player.activeEngine == .nativeAVPlayer {
                            showNativeFullscreen = true
                        } else {
                            player.browser.enterFullscreenVideo()
                        }
                    } label: {
                        Label("ดูวิดีโอเต็มจอ HD", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }

                Button {
                    onStartBlackout()
                } label: {
                    Label("โหมดพักจอดำ (ประหยัดแบต)", systemImage: "moon.fill")
                }

                Button {
                    player.toggleMixWithGames()
                } label: {
                    Label(
                        settings.mixWithGames ? "ปิดโหมดเล่นเพลงคลอเกม" : "เปิดเพลงคลอขณะเล่นเกม",
                        systemImage: settings.mixWithGames ? "lock.fill" : "gamecontroller.fill"
                    )
                }

                Divider()

                Button {
                    onOpenShield()
                } label: {
                    Label("ตั้งค่าตัวบล็อกโฆษณา", systemImage: "shield.lefthalf.filled")
                }
            } label: {
                actionPillLabel(title: "เพิ่มเติม", icon: "ellipsis.circle.fill", active: false)
            }
        }
    }

    private func actionPillLabel(title: String, icon: String, active: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(active ? crimsonBg : bgCard)
        .foregroundColor(active ? crimson : .white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? crimson.opacity(0.6) : border, lineWidth: 1))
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

            LazyVStack(spacing: 8) {
                ForEach(player.upNextQueue.prefix(20)) { item in
                    Button {
                        player.playFromUpNext(item)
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
