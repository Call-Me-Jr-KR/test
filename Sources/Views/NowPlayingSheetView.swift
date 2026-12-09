import SwiftUI
import UIKit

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
    @State private var showLyrics = false
    @State private var showTrackInfo = false
    @State private var volumeDragValue: Double? = nil

    private var bgDark: Color {
        settings.oledPureBlackEnabled
            ? Color.black
            : Color(red: 13/255, green: 13/255, blue: 15/255)
    }
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 44/255)
    private let border = Color(red: 48/255, green: 48/255, blue: 56/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            // Subtle dynamic album-art ambient glow (disabled in OLED Pure Black mode)
            if !settings.oledPureBlackEnabled, let art = player.currentArtworkImage {
                Image(uiImage: art)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 70)
                    .opacity(0.22)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                topBar

                ScrollView {
                    VStack(spacing: 14) {
                        if showLyrics {
                            lyricsStageView
                        } else {
                            mediaStageView
                        }
                        titleAndSaveRow
                        seekBarSection
                        if let skipped = player.lastSkippedSegment {
                            sponsorSkipUndoBar(skipped)
                        }
                        if player.loopPointA != nil {
                            abLoopStatusBar
                        }
                        transportControlsRow
                        volumeSliderRow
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
        }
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
        .alert("ข้อมูลสตรีม / ไฟล์", isPresented: $showTrackInfo) {
            Button("คัดลอกลิงก์") {
                UIPasteboard.general.string = player.currentVideo?.watchUrl ?? player.currentTrackUrl
                player.showToast("คัดลอกลิงก์แล้ว!")
            }
            Button("ปิด", role: .cancel) {}
        } message: {
            Text(trackInfoSummary)
        }
        .onAppear {
            if !settings.mixWithGames {
                settings.musicVolume = AudioSessionManager.shared.currentSystemVolumePercent()
            }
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
            if showLyrics {
                player.loadLyricsForCurrentTrack(force: true)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Bar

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
                HStack(spacing: 5) {
                    Text(player.engineBadgeText)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(player.activeEngine == .nativeAVPlayer ? emeraldFg : crimson)
                    if !player.sponsorSegments.isEmpty && settings.sponsorBlockEnabled {
                        Text("SB \(player.sponsorSegments.count)")
                            .font(.system(size: 9.5, weight: .heavy))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(amberBg)
                            .foregroundColor(amberFg)
                            .clipShape(Capsule())
                    }
                }
                Text("ไร้โฆษณา • ปิดจอฟังต่อได้")
                    .font(.system(size: 10.5))
                    .foregroundColor(textMuted)
            }

            Spacer()

            if player.sourceKind == .youtube {
                Button {
                    if showLyrics { showLyrics = false }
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

    // MARK: - Media Stage (Native Video HD / Offline Embedded Art / Remote Art / WebView Fallback)

    private var mediaStageView: some View {
        ZStack {
            if player.activeEngine == .webFallback {
                LiteWebViewRepresentable(webView: player.browser.webView, isActiveHost: true)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(crimson.opacity(0.45), lineWidth: 1))
            } else if (!settings.audioOnlyEco && player.sourceKind == .youtube) || player.isPlayingOfflineVideo {
                if showNativeFullscreen {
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
                Color.clear
                    .frame(height: 230)
                    .overlay {
                        if let localArt = player.currentArtworkImage {
                            Image(uiImage: localArt)
                                .resizable()
                                .scaledToFill()
                        } else if let thumb = player.nowPlayingThumbnailUrl, let url = URL(string: thumb) {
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

    // MARK: - Synced Lyrics Stage (Auto-Scroll + Tap-to-Seek + Copy)

    private var activeLyricLineId: Int? {
        guard let lyrics = player.currentLyrics, lyrics.isSynced else { return nil }
        let now = player.currentTime + 0.25
        var current: Int? = nil
        for line in lyrics.lines {
            if let t = line.timeSeconds, t <= now {
                current = line.id
            } else if let t = line.timeSeconds, t > now {
                break
            }
        }
        return current
    }

    private var lyricsStageView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(
                    player.currentLyrics?.isSynced == true ? "เนื้อเพลง (ซิงก์เวลา)" : "เนื้อเพลง",
                    systemImage: "quote.bubble.fill"
                )
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(crimson)

                Spacer()

                if let lyrics = player.currentLyrics {
                    Button {
                        UIPasteboard.general.string = lyrics.plainText
                        player.showToast("คัดลอกเนื้อเพลงแล้ว!")
                    } label: {
                        Label("คัดลอก", systemImage: "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }

                Button {
                    player.loadLyricsForCurrentTrack(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(bgChip)
                        .foregroundColor(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel("โหลดเนื้อเพลงใหม่")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showLyrics = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(bgChip)
                        .foregroundColor(textMuted)
                        .clipShape(Circle())
                }
                .accessibilityLabel("ปิดหน้าเนื้อเพลง")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(bgCard.opacity(0.95))

            Divider().background(border)

            if player.isLoadingLyrics {
                VStack(spacing: 10) {
                    ProgressView().tint(crimson)
                    Text("กำลังค้นหาเนื้อเพลง...")
                        .font(.system(size: 12.5))
                        .foregroundColor(textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = player.currentLyrics {
                let activeId = activeLyricLineId
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 11) {
                            ForEach(lyrics.lines) { line in
                                let isActive = (activeId == line.id)
                                Button {
                                    if let t = line.timeSeconds {
                                        player.seek(to: t)
                                    }
                                } label: {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 16.5 : 14, weight: isActive ? .bold : .medium))
                                        .foregroundColor(isActive ? .white : (lyrics.isSynced ? textMuted.opacity(0.75) : .white.opacity(0.9)))
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, isActive ? 2 : 0)
                                }
                                .buttonStyle(.plain)
                                .id(line.id)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                    .onChange(of: activeId) { newId in
                        if let target = newId {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 28))
                        .foregroundColor(textMuted.opacity(0.65))
                    Text(player.lyricsErrorMessage ?? "ไม่พบเนื้อเพลงสำหรับเพลงนี้")
                        .font(.system(size: 13))
                        .foregroundColor(textMuted)
                    Button("ลองค้นหาอีกครั้ง") {
                        player.loadLyricsForCurrentTrack(force: true)
                    }
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(bgChip)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 250)
        .background(bgCard.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(crimson.opacity(0.4), lineWidth: 1))
    }

    // MARK: - Title + RYD Stats + Lyrics & Heart Buttons

    private var titleAndSaveRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.nowPlayingTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(player.nowPlayingSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundColor(textMuted)
                        .lineLimit(1)

                    if settings.returnDislikeEnabled, let votes = player.currentVoteStats {
                        HStack(spacing: 5) {
                            Label(votes.formattedLikes, systemImage: "hand.thumbsup.fill")
                            Text("•")
                            Label(votes.formattedDislikes, systemImage: "hand.thumbsdown.fill")
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(bgChip.opacity(0.85))
                        .foregroundColor(textMuted)
                        .clipShape(Capsule())
                    }
                }
            }

            Spacer(minLength: 4)

            if player.sourceKind != .radio && player.sourceKind != .none {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showLyrics.toggle()
                    }
                    if showLyrics {
                        player.loadLyricsForCurrentTrack()
                    }
                } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 17))
                        .frame(width: 40, height: 40)
                        .background(showLyrics ? crimson : bgChip)
                        .foregroundColor(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel(showLyrics ? "ซ่อนเนื้อเพลง" : "แสดงเนื้อเพลง")
            }

            if player.sourceKind != .localFile {
                Button {
                    player.saveCurrentTrack()
                } label: {
                    Image(systemName: player.isCurrentTrackSaved ? "heart.fill" : "heart")
                        .font(.system(size: 17))
                        .frame(width: 40, height: 40)
                        .background(crimsonBg)
                        .foregroundColor(crimson)
                        .clipShape(Circle())
                }
                .accessibilityLabel(player.isCurrentTrackSaved ? "บันทึกไว้ในเพลย์ลิสต์แล้ว" : "บันทึกเข้าเพลย์ลิสต์")
            }
        }
    }

    // MARK: - Seek Bar (with SponsorBlock & A-B Loop Timeline Markers)

    private var seekBarSection: some View {
        let isLiveNow = (player.sourceKind == .radio) || (player.currentVideo?.isLive ?? false) || (player.currentStream?.isLive ?? false)
        let validDuration = player.duration.isFinite && player.duration > 0 && !isLiveNow
        let maxDur = validDuration ? player.duration : 1.0
        let safeCurrent = player.currentTime.isFinite ? max(0, min(maxDur, player.currentTime)) : 0

        return VStack(spacing: 4) {
            if validDuration {
                // Visual timeline markers for SponsorBlock segments & A-B Loop
                if (!player.sponsorSegments.isEmpty && settings.sponsorBlockEnabled) || player.loopPointA != nil {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            if settings.sponsorBlockEnabled {
                                ForEach(player.sponsorSegments) { seg in
                                    let sFrac = max(0, min(1, seg.startTime / maxDur))
                                    let eFrac = max(sFrac, min(1, seg.endTime / maxDur))
                                    let w = max(3, geo.size.width * CGFloat(eFrac - sFrac))
                                    Capsule()
                                        .fill(seg.category == "sponsor" ? emeraldFg : amberFg)
                                        .frame(width: w)
                                        .offset(x: geo.size.width * CGFloat(sFrac))
                                }
                            }
                            if let a = player.loopPointA {
                                let aFrac = max(0, min(1, a / maxDur))
                                let bFrac = max(aFrac, min(1, (player.loopPointB ?? a) / maxDur))
                                let w = max(4, geo.size.width * CGFloat(bFrac - aFrac))
                                Capsule()
                                    .fill(blueFg)
                                    .frame(width: w)
                                    .offset(x: geo.size.width * CGFloat(aFrac))
                            }
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 2)
                }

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

    private func sponsorSkipUndoBar(_ seg: SponsorSegment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "forward.frame.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(amberFg)
            Text("ข้าม\(seg.thaiCategoryLabel)แล้ว")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer()
            Button("ย้อนดู") {
                player.undoLastSponsorSkip()
            }
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(amberFg)
            .foregroundColor(.black)
            .clipShape(Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(amberBg)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var abLoopStatusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "repeat")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(blueFg)
            if let a = player.loopPointA, let b = player.loopPointB {
                Text("วนซ้ำ A-B: \(formatTime(a)) ↔ \(formatTime(b))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white)
            } else if let a = player.loopPointA {
                Text("จุด A: \(formatTime(a)) • แตะตั้งจุด B เพื่อเริ่มวน")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white)
            }
            Spacer()
            if player.loopPointB == nil {
                Button("ตั้งจุด B") {
                    player.setLoopPointB()
                }
                .font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(blueFg)
                .foregroundColor(.black)
                .clipShape(Capsule())
            }
            Button("ปิด") {
                player.clearABLoop()
            }
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(bgChip)
            .foregroundColor(.white)
            .clipShape(Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(blueBg)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Transport Controls (with 3-State Repeat: Off / All / Repeat-1)

    private var transportControlsRow: some View {
        HStack(spacing: 22) {
            Button {
                settings.shuffleEnabled.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(settings.shuffleEnabled ? crimson : textMuted)
            }
            .accessibilityLabel("สุ่มเพลง")

            Button {
                player.playPrevious()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }
            .accessibilityLabel("เพลงก่อนหน้า")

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
            .accessibilityLabel(player.isPlaying ? "หยุดชั่วคราว" : "เล่น")

            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }
            .accessibilityLabel("เพลงถัดไป")

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: settings.repeatOneEnabled ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(
                        settings.repeatOneEnabled ? crimson : (settings.repeatPlaylist ? emeraldFg : textMuted)
                    )
            }
            .accessibilityLabel("โหมดเล่นซ้ำ")
        }
        .padding(.vertical, 4)
    }

    // MARK: - Sleek In-Player Fine Volume Bar (1% Resolution)

    private var volumeSliderRow: some View {
        let effectiveVol = settings.isMuted ? 0.0 : (volumeDragValue ?? Double(settings.musicVolume))
        return HStack(spacing: 10) {
            Button {
                player.toggleMute()
            } label: {
                Image(systemName: settings.isMuted || settings.musicVolume == 0 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(settings.isMuted ? crimson : textMuted)
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel(settings.isMuted ? "เปิดเสียง" : "ปิดเสียง")

            Slider(
                value: Binding(
                    get: { effectiveVol },
                    set: { newVal in
                        let clamped = max(0, min(100, newVal))
                        volumeDragValue = clamped
                        player.setVolumeExact(Int(clamped.rounded()))
                    }
                ),
                in: 0...100,
                onEditingChanged: { editing in
                    if !editing {
                        volumeDragValue = nil
                    }
                }
            )
            .tint(.white)

            Text(settings.isMuted ? "0%" : "\(Int(effectiveVol.rounded()))%")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(textMuted)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(bgCard.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border.opacity(0.7), lineWidth: 0.7))
    }

    // MARK: - Clean 4-Action Bar (Download / Sleep Timer / Speed / More)

    private var quickActionsStrip: some View {
        HStack(spacing: 8) {
            if player.sourceKind == .youtube {
                Menu {
                    Button {
                        player.downloadCurrentAudio()
                    } label: {
                        Label("ดาวน์โหลดเฉพาะเสียง (M4A พร้อมปก)", systemImage: "music.note")
                    }
                    Button {
                        player.downloadCurrentVideo()
                    } label: {
                        Label("ดาวน์โหลดวิดีโอ (MP4)", systemImage: "film")
                    }
                    Divider()
                    Button {
                        player.saveCurrentCoverToPhotos()
                    } label: {
                        Label("บันทึกภาพปกเข้าอัลบั้มรูป", systemImage: "photo.on.rectangle.angled")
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

            if player.sourceKind != .radio {
                Menu {
                    ForEach([0.75, 0.85, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                        Button {
                            player.setPlaybackSpeed(rate)
                        } label: {
                            let label = String(format: "%.2fx", rate)
                            let isCur = abs(settings.playbackSpeed - rate) < 0.03
                            Label(rate == 1.0 ? "ปกติ (1.0x)" : label, systemImage: isCur ? "checkmark" : "speedometer")
                        }
                    }
                    Divider()
                    Button {
                        player.toggleVarispeedPitch()
                    } label: {
                        Label(
                            settings.varispeedPitchEnabled ? "เสียงเปลี่ยนตามสปีด (Slowed/Nightcore) ✓" : "เปิดโหมดเสียง Slowed / Nightcore",
                            systemImage: "waveform.path.ecg"
                        )
                    }
                } label: {
                    actionPillLabel(
                        title: abs(settings.playbackSpeed - 1.0) < 0.01 ? "ความเร็ว" : String(format: "%.2fx", settings.playbackSpeed),
                        icon: "speedometer",
                        active: abs(settings.playbackSpeed - 1.0) > 0.01 || settings.varispeedPitchEnabled
                    )
                }
            }

            Menu {
                if player.canUseVideoPresentation {
                    Button {
                        if showLyrics { showLyrics = false }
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

                if player.currentArtworkImage != nil || player.nowPlayingThumbnailUrl != nil {
                    Button {
                        player.saveCurrentCoverToPhotos()
                    } label: {
                        Label("บันทึกภาพปกเข้าอัลบั้มรูป", systemImage: "photo.on.rectangle.angled")
                    }
                }

                if player.sourceKind != .radio && player.duration > 2 {
                    Menu("วนซ้ำท่อนที่ชอบ (A-B Loop)") {
                        Button { player.setLoopPointA() } label: {
                            Label("ตั้งจุดเริ่ม (A) ตอนนี้", systemImage: "a.circle")
                        }
                        Button { player.setLoopPointB() } label: {
                            Label("ตั้งจุดจบ (B) ตอนนี้", systemImage: "b.circle")
                        }
                        if player.loopPointA != nil {
                            Divider()
                            Button(role: .destructive) { player.clearABLoop() } label: {
                                Label("ปิดการวนซ้ำ A-B", systemImage: "xmark.circle")
                            }
                        }
                    }
                }

                Button {
                    let link = player.currentVideo?.watchUrl ?? player.currentTrackUrl
                    UIPasteboard.general.string = link
                    player.showToast("คัดลอกลิงก์เพลงแล้ว!")
                } label: {
                    Label("คัดลอกลิงก์เพลง", systemImage: "link")
                }

                Divider()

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
                    showTrackInfo = true
                } label: {
                    Label("ดูข้อมูลสตรีม / ไฟล์", systemImage: "info.circle")
                }

                Button {
                    onOpenShield()
                } label: {
                    Label("ตั้งค่าตัวบล็อกโฆษณา", systemImage: "shield.lefthalf.filled")
                }
            } label: {
                actionPillLabel(title: "เพิ่มเติม", icon: "ellipsis.circle.fill", active: player.loopPointA != nil)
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
            HStack(spacing: 6) {
                Text(player.activeYouTubePlaylistTitle ?? "เพลงถัดไป (UP NEXT)")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.6)
                    .foregroundColor(textMuted)
                    .lineLimit(1)
                Spacer()
                if !player.activeYouTubePlaylistTracks.isEmpty {
                    Button {
                        player.downloadActiveYouTubePlaylistAudio()
                    } label: {
                        Label("โหลด M4A", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(crimsonBg)
                            .foregroundColor(crimson)
                            .clipShape(Capsule())
                    }

                    Button {
                        player.saveActiveYouTubePlaylistToLibrary()
                    } label: {
                        Label("เก็บเข้าคลัง", systemImage: "tray.and.arrow.down.fill")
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

    private var trackInfoSummary: String {
        var lines: [String] = []
        lines.append("ชื่อ: \(player.nowPlayingTitle)")
        lines.append("แหล่งที่มา: \(player.engineBadgeText)")
        if let stream = player.currentStream {
            lines.append("ไคลเอนต์ YouTube: \(stream.sourceClient)")
            lines.append("Video ID: \(stream.videoId)")
        }
        if player.duration > 0 {
            lines.append("ความยาว: \(formatTime(player.duration))")
        }
        if !player.sponsorSegments.isEmpty {
            lines.append("SponsorBlock: พบ \(player.sponsorSegments.count) ช่วงข้ามอัตโนมัติ")
        }
        if let votes = player.currentVoteStats {
            lines.append("ถูกใจ/ไม่ถูกใจ: 👍 \(votes.formattedLikes) / 👎 \(votes.formattedDislikes) (\(votes.likePercentText))")
        }
        return lines.joined(separator: "\n")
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
