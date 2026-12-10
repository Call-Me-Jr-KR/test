import AVFoundation
import MediaPlayer
import SwiftUI

struct PlayerSheetView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var isDragging = false
    @State private var dragSec: Double = 0
    @StateObject private var volumeObserver = SystemVolumeObserver()

    private let bgDark = Color(red: 13/255, green: 13/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 44/255)
    private let border = Color(red: 48/255, green: 48/255, blue: 56/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 175/255)

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 16) {
                    mediaStage
                    titleRow
                    seekBar
                    if let skipped = player.lastSkippedSegment {
                        sponsorUndoPill(skipped)
                    }
                    transportControls
                    volumeRow
                    quickActionsRow
                    if !player.upNextQueue.isEmpty {
                        upNextPreview
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .background(bgDark.ignoresSafeArea())
        .onChange(of: player.currentTrack?.id) { _ in
            isDragging = false
            dragSec = 0
        }
        .onAppear { volumeObserver.start() }
        .onDisappear { volumeObserver.stop() }
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(bgChip)
                    .foregroundColor(.white)
                    .clipShape(Circle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(settings.audioOnlyMode ? "โหมดฟังเฉพาะเสียง" : "วิดีโอไร้โฆษณา")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(emeraldFg)
                Text("ปิดหน้าจอเล่นต่อเนื่องได้")
                    .font(.system(size: 10.5))
                    .foregroundColor(textMuted)
            }

            Spacer()

            Button {
                settings.audioOnlyMode.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: settings.audioOnlyMode ? "headphones" : "play.tv.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(settings.audioOnlyMode ? "ฟังเสียง" : "ดูวิดีโอ")
                        .font(.system(size: 12, weight: .bold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(settings.audioOnlyMode ? emeraldBg : crimson)
                .foregroundColor(settings.audioOnlyMode ? emeraldFg : .white)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var mediaStage: some View {
        ZStack {
            if !settings.audioOnlyMode {
                PersistentWebStageView(webView: player.engine.webView, isActiveHost: true)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
            } else {
                Color.clear
                    .frame(height: 220)
                    .overlay {
                        if let art = player.currentArtwork {
                            Image(uiImage: art)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                LinearGradient(colors: [crimsonBg, bgCard], startPoint: .topLeading, endPoint: .bottomTrailing)
                                Image(systemName: "music.note")
                                    .font(.system(size: 54, weight: .bold))
                                    .foregroundColor(crimson)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(crimson.opacity(0.4), lineWidth: 1))
            }

            if player.isLoading {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.25)
                    .padding(14)
                    .background(Color.black.opacity(0.65))
                    .clipShape(Circle())
            }
        }
    }

    private var titleRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.currentTrack?.title ?? "KONG_TUBE")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(player.currentTrack?.channel.isEmpty == false ? player.currentTrack!.channel : "YouTube")
                    .font(.system(size: 13))
                    .foregroundColor(textMuted)
                    .lineLimit(1)
            }
            Spacer()
            if let cur = player.currentTrack {
                let saved = library.isSaved(cur.id)
                Button { player.toggleSaveCurrentTrack() } label: {
                    Image(systemName: saved ? "heart.fill" : "heart")
                        .font(.system(size: 18))
                        .frame(width: 42, height: 42)
                        .background(crimsonBg)
                        .foregroundColor(crimson)
                        .clipShape(Circle())
                }
            }
        }
    }

    private var seekBar: some View {
        let isLive = player.currentTrack?.isLive ?? false
        let validDur = player.duration.isFinite && player.duration > 0 && !isLive
        let maxD = validDur ? player.duration : 1.0
        let safeCur = player.currentTime.isFinite ? max(0, min(maxD, player.currentTime)) : 0

        return VStack(spacing: 4) {
            if validDur {
                Slider(
                    value: Binding(
                        get: { isDragging ? dragSec : safeCur },
                        set: { dragSec = max(0, min(maxD, $0)) }
                    ),
                    in: 0...maxD,
                    onEditingChanged: { editing in
                        if editing {
                            dragSec = safeCur
                            isDragging = true
                        } else {
                            let target = dragSec
                            isDragging = false
                            player.seek(to: target)
                        }
                    }
                )
                .tint(crimson)

                HStack {
                    Text(formatTime(isDragging ? dragSec : safeCur))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                    Spacer()
                    Text(formatTime(player.duration))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                }
            } else {
                HStack(spacing: 6) {
                    Circle().fill(crimson).frame(width: 7, height: 7)
                    Text(isLive ? "LIVE STREAM" : "กำลังโหลดสตรีม...")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(textMuted)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func sponsorUndoPill(_ seg: YouTubeSearchService.SponsorSegment) -> some View {
        HStack {
            Text("⚡ ข้าม\(seg.thaiLabel)แล้ว")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
            Spacer()
            Button("ย้อนดู") { player.undoLastSponsorSkip() }
                .font(.system(size: 11.5, weight: .bold))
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

    private var transportControls: some View {
        HStack(spacing: 24) {
            Button { settings.shuffleEnabled.toggle() } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(settings.shuffleEnabled ? crimson : textMuted)
            }

            Button { player.playPrevious() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .frame(width: 66, height: 66)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .clipShape(Circle())
            }

            Button { player.playNext() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            Button { player.cycleRepeatMode() } label: {
                Image(systemName: settings.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(
                        settings.repeatMode == .one ? crimson : (settings.repeatMode == .all ? emeraldFg : textMuted)
                    )
            }
        }
        .padding(.vertical, 4)
    }

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: volumeObserver.percent == 0 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                .font(.system(size: 13))
                .foregroundColor(volumeObserver.percent == 0 ? crimson : textMuted)

            NativeSystemVolumeSlider { pct in
                if volumeObserver.percent != pct {
                    volumeObserver.percent = pct
                }
            }
            .frame(height: 28)

            Text("\(volumeObserver.percent)%")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(textMuted)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var quickActionsRow: some View {
        HStack(spacing: 8) {
            // Sleep Timer
            Menu {
                Button("ปิดตัวตั้งเวลา") { player.cancelSleepTimer() }
                Button("หยุดเมื่อจบเพลงนี้") { player.setSleepAtEndOfTrack() }
                Divider()
                ForEach([15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) นาที") { player.setSleepTimer(minutes: m) }
                }
            } label: {
                pillBtn(title: player.sleepBadge ?? "ตั้งเวลาปิด", icon: "timer", active: player.sleepBadge != nil)
            }

            // Playback Speed
            Menu {
                ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                    Button(rate == 1.0 ? "ปกติ (1.0x)" : String(format: "%.2fx", rate)) {
                        player.setSpeed(rate)
                    }
                }
            } label: {
                pillBtn(
                    title: abs(settings.playbackSpeed - 1.0) < 0.01 ? "ความเร็ว" : String(format: "%.2fx", settings.playbackSpeed),
                    icon: "speedometer",
                    active: abs(settings.playbackSpeed - 1.0) > 0.01
                )
            }

            // OLED Blackout
            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    player.showBlackoutOverlay = true
                }
            } label: {
                pillBtn(title: "พักจอดำ", icon: "moon.fill", active: false)
            }
        }
    }

    private func pillBtn(title: String, icon: String, active: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(active ? crimsonBg : bgCard)
        .foregroundColor(active ? crimson : .white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? crimson.opacity(0.6) : border, lineWidth: 1))
    }

    private var upNextPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("เพลงถัดไป (\(player.upNextQueue.count))")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(textMuted)

            LazyVStack(spacing: 7) {
                ForEach(player.upNextQueue.prefix(12)) { item in
                    Button { player.playFromQueue(item) } label: {
                        HStack(spacing: 10) {
                            AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Rectangle().fill(bgChip)
                                }
                            }
                            .frame(width: 66, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(item.channel)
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
        .padding(.top, 4)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: - Native Apple Hardware Volume Slider (100% iOS 16-27 Compatible)

private struct NativeSystemVolumeSlider: UIViewRepresentable {
    var onVolumeChange: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onVolumeChange: onVolumeChange)
    }

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        context.coordinator.onVolumeChange = onVolumeChange
        context.coordinator.attach(to: uiView)
    }

    final class Coordinator: NSObject {
        var onVolumeChange: (Int) -> Void
        private weak var attachedSlider: UISlider?
        private var sliderValueObs: NSKeyValueObservation?

        init(onVolumeChange: @escaping (Int) -> Void) {
            self.onVolumeChange = onVolumeChange
        }

        func attach(to volumeView: MPVolumeView) {
            guard attachedSlider == nil else { return }
            if let slider = findSlider(in: volumeView) {
                bind(slider)
            } else {
                // MPVolumeView sometimes constructs its internal MPVolumeSlider on the next layout pass
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak volumeView] in
                    guard let self, let volumeView, self.attachedSlider == nil else { return }
                    if let slider = self.findSlider(in: volumeView) {
                        self.bind(slider)
                    }
                }
            }
        }

        private func findSlider(in view: UIView) -> UISlider? {
            if let s = view as? UISlider { return s }
            for sub in view.subviews {
                if let hit = findSlider(in: sub) { return hit }
            }
            return nil
        }

        private func bind(_ slider: UISlider) {
            attachedSlider = slider
            slider.isContinuous = true
            slider.addTarget(self, action: #selector(sliderChanged(_:)), for: .valueChanged)
            sliderValueObs = slider.observe(\.value, options: [.new]) { [weak self] s, _ in
                self?.emit(s.value)
            }
            emit(slider.value)
        }

        @objc private func sliderChanged(_ sender: UISlider) {
            emit(sender.value)
        }

        private func emit(_ value: Float) {
            guard value.isFinite else { return }
            let pct = max(0, min(100, Int((value * 100.0).rounded())))
            DispatchQueue.main.async { [weak self] in
                self?.onVolumeChange(pct)
            }
        }
    }
}

@MainActor
private final class SystemVolumeObserver: ObservableObject {
    @Published var percent: Int = 50
    private var observation: NSKeyValueObservation?
    private var pollTimer: Timer?

    init() {
        let vol = AVAudioSession.sharedInstance().outputVolume
        self.percent = max(0, min(100, Int((vol * 100.0).rounded())))
    }

    func start() {
        let session = AVAudioSession.sharedInstance()
        self.percent = max(0, min(100, Int((session.outputVolume * 100.0).rounded())))
        if observation == nil {
            self.observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
                guard let vol = change.newValue else { return }
                let pct = max(0, min(100, Int((vol * 100.0).rounded())))
                Task { @MainActor in
                    self?.percent = pct
                }
            }
        }
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            let vol = AVAudioSession.sharedInstance().outputVolume
            let pct = max(0, min(100, Int((vol * 100.0).rounded())))
            Task { @MainActor in
                guard let self, self.percent != pct else { return }
                self.percent = pct
            }
        }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        observation?.invalidate()
        observation = nil
    }
}
