import SwiftUI
import UIKit

private enum MixOverlayMode: String, CaseIterable, Identifiable {
    case decks = "Decks"
    case stems = "Stems"
    case pads = "Pads"
    case xyfx = "FX"
    case sampler = "Samp"
    case crate = "Crate"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .decks: return "opticaldisc.fill"
        case .stems: return "waveform.path.ecg"
        case .pads: return "square.grid.2x2.fill"
        case .xyfx: return "sparkles"
        case .sampler: return "waveform.badge.plus"
        case .crate: return "tray.full.fill"
        }
    }
}

struct KongMixRootView: View {
    @ObservedObject var mixer: KongMixController
    @ObservedObject var library: MixLibraryStore
    @ObservedObject var auth: KongMixAuthService

    @State private var overlayMode: MixOverlayMode = .decks
    @State private var portraitShowEQ: Bool = false
    @State private var pickerDeck: MixDeckID? = nil
    @State private var pickerCrateMode: Bool = false
    @State private var fxTargetDeck: MixDeckID = .a
    @State private var showRecordingsSheet: Bool = false
    @State private var showQuickGuide: Bool = false
    @State private var showSignOutConfirm: Bool = false

    private let bgDark = Color(red: 8/255, green: 9/255, blue: 13/255)
    private let bgDeck = Color(red: 17/255, green: 19/255, blue: 26/255)
    private let bgDeckTop = Color(red: 23/255, green: 26/255, blue: 35/255)
    private let bgPanel = Color(red: 28/255, green: 31/255, blue: 41/255)
    private let border = Color(red: 46/255, green: 50/255, blue: 64/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let crimsonB = Color(red: 255/255, green: 45/255, blue: 85/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let purple = Color(red: 168/255, green: 85/255, blue: 247/255)
    private let textMuted = Color(red: 150/255, green: 155/255, blue: 170/255)

    var body: some View {
        ZStack {
            KongMixWebHostView(webView: mixer.extractorWebView)
                .frame(width: 320, height: 180)
                .allowsHitTesting(false)

            bgDark.ignoresSafeArea()

            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height
                if isLandscape {
                    landscapeDjayConsole(size: geo.size)
                } else {
                    portraitDjayConsole
                }
            }

            if let toast = mixer.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(bgPanel.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(cyanA.opacity(0.7), lineWidth: 1))
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
                        .padding(.bottom, 16)
                }
                .allowsHitTesting(false)
            }
        }
        .sheet(item: Binding(
            get: {
                if pickerCrateMode { return MixPickerItem(deckId: nil) }
                return pickerDeck.map { MixPickerItem(deckId: $0) }
            },
            set: { item in
                if item == nil {
                    pickerDeck = nil
                    pickerCrateMode = false
                }
            }
        )) { item in
            KongMixTrackPickerSheet(
                deckId: item.deckId,
                library: library,
                auth: auth,
                onLoadDeck: { track, deck in
                    mixer.loadTrack(track, into: deck, library: library)
                },
                onAddCrate: { track in
                    if library.addToCrate(track) {
                        mixer.preCacheTrackForCrate(track)
                        mixer.showToast("เพิ่มเข้าตะกร้า & กำลังโหลดเตรียมเล่น (\(library.crateTracks.count) เพลง)")
                    } else {
                        mixer.showToast("เพลงนี้อยู่ในตะกร้าแล้ว")
                    }
                }
            )
        }
        .sheet(isPresented: $auth.showLoginSheet) {
            KongMixLoginSheet(auth: auth, mixer: mixer)
        }
        .sheet(isPresented: $showRecordingsSheet) {
            MixRecordingsSheet(mixer: mixer)
        }
        .sheet(isPresented: $showQuickGuide) {
            MixQuickGuideSheet()
        }
        .confirmationDialog("ออกจากระบบบัญชี Google / YouTube?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("ออกจากระบบ", role: .destructive) {
                Task {
                    await auth.signOut()
                    mixer.showToast("ออกจากระบบแล้ว")
                }
            }
            Button("ยกเลิก", role: .cancel) {}
        }
    }

    // =========================================================================
    // MARK: - LANDSCAPE PRO DJ CONSOLE (Clean 2-Tier Header + 3-Column Hardware)
    // =========================================================================

    private func landscapeDjayConsole(size: CGSize) -> some View {
        let platterSize = min(max(106, size.height * 0.36), 184)
        return VStack(spacing: 4) {
            landscapeTopToolbar

            // Tier 2: Spacious Deck A/B Header Cards + Framed Pioneer Waveform Stage
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    MixDeckHeaderCard(deck: mixer.deckA, accent: cyanA) { pickerDeck = .a }
                    MixDeckHeaderCard(deck: mixer.deckB, accent: crimsonB) { pickerDeck = .b }
                }

                VStack(spacing: 2) {
                    MixPhaseMeterBar(deckA: mixer.deckA, deckB: mixer.deckB, accentA: cyanA, accentB: crimsonB)
                    HStack(spacing: 6) {
                        MixRGBOverviewStrip(deck: mixer.deckA, accent: cyanA, rgbMode: library.rgbWaveformMode)
                        MixRGBOverviewStrip(deck: mixer.deckB, accent: crimsonB, rgbMode: library.rgbWaveformMode)
                    }
                    MixRGBScrollingWaveform(
                        deckA: mixer.deckA,
                        deckB: mixer.deckB,
                        accentA: cyanA,
                        accentB: crimsonB,
                        rgbMode: library.rgbWaveformMode
                    )
                }
                .padding(3)
                .background(Color.black.opacity(0.62))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.10), lineWidth: 0.8))
            }
            .padding(.horizontal, 8)

            // Main 3-Column Hardware Console: [DECK A] | [PRO MIXER] | [DECK B]
            HStack(spacing: 6) {
                if overlayMode == .crate {
                    djCrateFullPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    landscapeDeckColumn(deck: mixer.deckA, otherDeck: mixer.deckB, accent: cyanA, platterSize: platterSize) {
                        pickerDeck = .a
                    }

                    landscapeCenterMixer
                        .frame(width: min(max(230, size.width * 0.31), 308))

                    landscapeDeckColumn(deck: mixer.deckB, otherDeck: mixer.deckA, accent: crimsonB, platterSize: platterSize) {
                        pickerDeck = .b
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
            .frame(maxHeight: .infinity)
        }
    }

    private var landscapeTopToolbar: some View {
        HStack(spacing: 6) {
            // Left: Brand + Live REC
            HStack(spacing: 5) {
                Image(systemName: "dial.high.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(cyanA)
                Text("Kong MIX")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundColor(.white)
            }

            recToolbarButtons

            Spacer(minLength: 4)

            // Center: Unified Pro Segmented Mode Dock
            HStack(spacing: 2) {
                ForEach(MixOverlayMode.allCases) { m in
                    let active = (overlayMode == m)
                    let stemActive = (m == .stems && (mixer.deckA.anyStemModified || mixer.deckB.anyStemModified))
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) { overlayMode = m }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: m.icon).font(.system(size: 9.5, weight: .bold))
                            if m == .crate && !library.crateTracks.isEmpty {
                                Text("Crate \(library.crateTracks.count)").font(.system(size: 9.5, weight: .bold)).lineLimit(1)
                            } else {
                                Text(m.rawValue).font(.system(size: 9.5, weight: .bold)).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            active ? Color.white
                            : (stemActive ? purple.opacity(0.32)
                            : (m == .crate && !library.crateTracks.isEmpty ? amber.opacity(0.22) : Color.clear))
                        )
                        .foregroundColor(
                            active ? .black
                            : (stemActive ? purple
                            : (m == .crate && !library.crateTracks.isEmpty ? amber : Color(white: 0.72)))
                        )
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(2.5)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.8))

            Spacer(minLength: 4)

            // Right: RGB + Quick Guide (?) + Account
            Button {
                library.rgbWaveformMode.toggle()
                mixer.showToast(library.rgbWaveformMode ? "เวฟฟอร์ม 3-Band RGB (rekordbox)" : "เวฟฟอร์มสีประจำ Deck (djay)")
            } label: {
                Text("RGB")
                    .font(.system(size: 8.5, weight: .black))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(library.rgbWaveformMode ? LinearGradient(colors: [Color.blue, amber], startPoint: .leading, endPoint: .trailing) : LinearGradient(colors: [bgPanel, bgPanel], startPoint: .leading, endPoint: .trailing))
                    .foregroundColor(library.rgbWaveformMode ? .white : textMuted)
                    .clipShape(Capsule())
            }

            Button { showQuickGuide = true } label: {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(textMuted)
            }

            accountButton
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(LinearGradient(colors: [bgDeckTop, bgDeck], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7) }
    }

    private var recToolbarButtons: some View {
        HStack(spacing: 3) {
            Button { mixer.toggleRecording() } label: {
                HStack(spacing: 3) {
                    Circle()
                        .fill(mixer.isRecording ? Color.white : Color.red)
                        .frame(width: 6, height: 6)
                    Text(mixer.isRecording ? formatTime(mixer.recordingSeconds) : "REC")
                        .font(.system(size: 8.5, weight: .black))
                        .monospacedDigit()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4.5)
                .background(mixer.isRecording ? Color.red : Color.red.opacity(0.18))
                .foregroundColor(mixer.isRecording ? .white : .red)
                .clipShape(Capsule())
            }

            if !mixer.recordings.isEmpty {
                Button { showRecordingsSheet = true } label: {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 5)
                        .background(bgPanel)
                        .foregroundColor(textMuted)
                        .clipShape(Capsule())
                }
            }
        }
    }

    private func landscapeDeckColumn(
        deck: KongMixDeck,
        otherDeck: KongMixDeck,
        accent: Color,
        platterSize: CGFloat,
        isCompact: Bool = false,
        onPick: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 5) {
            Group {
                switch overlayMode {
                case .decks:
                    HStack(spacing: 5) {
                        if deck.deckId == .a {
                            verticalPitchRail(deck: deck, accent: accent)
                        }
                        MixProJogPlatter(deck: deck, accent: accent, size: platterSize, onEmptyTap: onPick)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if deck.deckId == .b {
                            verticalPitchRail(deck: deck, accent: accent)
                        }
                    }

                case .stems:
                    MixStemsPanel(deck: deck, accent: accent)

                case .pads:
                    deckPerformancePadsPanel(deck: deck, accent: accent)

                case .xyfx:
                    deckXYFXPanel(deck: deck, accent: accent)

                case .sampler:
                    deckHalfSamplerPanel(isDeckA: deck.deckId == .a)

                case .crate:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Tactile Pioneer CDJ Transport: Circular PLAY & CUE + Recessed Precision Tool Rail
            if isCompact {
                VStack(spacing: 4) {
                    HStack(spacing: 5) {
                        transportPlayCircle(deck: deck, accent: accent, diameter: 34)
                        transportCueCircle(deck: deck, diameter: 32)
                        HStack(spacing: 3) {
                            transportBrakeButton(deck: deck, flexible: true)
                            transportSpinButton(deck: deck, flexible: true)
                        }
                    }
                    HStack(spacing: 3) {
                        transportSyncButton(deck: deck, otherDeck: otherDeck, flexible: true)
                        transportTapButton(deck: deck, flexible: true)
                        transportPitchBendButtons(deck: deck, accent: accent, width: 24)
                    }
                }
            } else {
                HStack(spacing: 5) {
                    transportPlayCircle(deck: deck, accent: accent, diameter: 36)
                    transportCueCircle(deck: deck, diameter: 34)

                    // Recessed Precision Hardware Rail: SYNC | TAP | BRK | SPIN | ◄ ►
                    HStack(spacing: 3) {
                        transportSyncButton(deck: deck, otherDeck: otherDeck, flexible: true)
                        transportTapButton(deck: deck, flexible: false)
                        transportBrakeButton(deck: deck, flexible: false)
                        transportSpinButton(deck: deck, flexible: false)
                        transportPitchBendButtons(deck: deck, accent: accent, width: 20)
                    }
                    .padding(3)
                    .background(Color.black.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 0.7))
                }
            }
        }
        .padding(7)
        .background(LinearGradient(colors: [bgDeckTop, bgDeck], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(deck.isPlaying ? accent.opacity(0.65) : Color.white.opacity(0.11), lineWidth: deck.isPlaying ? 1.2 : 0.8)
        )
    }

    private func transportPlayCircle(deck: KongMixDeck, accent: Color, diameter: CGFloat) -> some View {
        Button {
            deck.togglePlay()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } label: {
            Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: diameter * 0.40, weight: .black))
                .frame(width: diameter, height: diameter)
                .background(
                    Circle().fill(
                        deck.isPlaying
                        ? LinearGradient(colors: [emerald, emerald.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [bgPanel, Color(white: 0.11)], startPoint: .top, endPoint: .bottom)
                    )
                )
                .foregroundColor(deck.isPlaying ? .black : emerald)
                .overlay(Circle().stroke(deck.isPlaying ? Color.white.opacity(0.8) : emerald.opacity(0.75), lineWidth: 1.6))
                .shadow(color: deck.isPlaying ? emerald.opacity(0.55) : .black.opacity(0.5), radius: deck.isPlaying ? 7 : 3)
        }
    }

    private func transportCueCircle(deck: KongMixDeck, diameter: CGFloat) -> some View {
        Text("CUE")
            .font(.system(size: 9.5, weight: .black))
            .frame(width: diameter, height: diameter)
            .background(
                Circle().fill(LinearGradient(colors: [bgPanel, Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
            )
            .foregroundColor(amber)
            .overlay(Circle().stroke(amber.opacity(0.8), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.45), radius: 3)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in deck.cuePressDown() }
                    .onEnded { _ in deck.cueRelease() }
            )
    }

    private func transportBrakeButton(deck: KongMixDeck, flexible: Bool) -> some View {
        Button { deck.vinylBrake() } label: {
            Text("BRK")
                .font(.system(size: 8.5, weight: .black))
                .frame(maxWidth: flexible ? .infinity : nil)
                .frame(width: flexible ? nil : 28, height: 28)
                .background(bgPanel)
                .foregroundColor(crimsonB)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func transportSpinButton(deck: KongMixDeck, flexible: Bool) -> some View {
        Button { deck.vinylBackspin() } label: {
            Text("SPIN")
                .font(.system(size: 8.5, weight: .black))
                .frame(maxWidth: flexible ? .infinity : nil)
                .frame(width: flexible ? nil : 30, height: 28)
                .background(deck.isBackspinning ? purple : purple.opacity(0.22))
                .foregroundColor(deck.isBackspinning ? .black : purple)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(purple.opacity(0.55), lineWidth: 0.8))
        }
    }

    private func transportSyncButton(deck: KongMixDeck, otherDeck: KongMixDeck, flexible: Bool) -> some View {
        let locked = (deck.track != nil && otherDeck.track != nil && abs(deck.effectiveBPM - otherDeck.effectiveBPM) < 0.8)
        return Button {
            deck.syncTempo(toTargetBPM: otherDeck.effectiveBPM)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Text("SYNC")
                .font(.system(size: 8.5, weight: .black))
                .frame(maxWidth: flexible ? .infinity : nil)
                .frame(width: flexible ? nil : 34, height: 28)
                .background(locked ? emerald : emerald.opacity(0.18))
                .foregroundColor(locked ? .black : emerald)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func transportTapButton(deck: KongMixDeck, flexible: Bool) -> some View {
        Button { deck.tapBPM() } label: {
            Text("TAP")
                .font(.system(size: 8.5, weight: .black))
                .frame(maxWidth: flexible ? .infinity : nil)
                .frame(width: flexible ? nil : 26, height: 28)
                .background(bgPanel)
                .foregroundColor(amber)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private func transportPitchBendButtons(deck: KongMixDeck, accent: Color, width: CGFloat) -> some View {
        Text("◄")
            .font(.system(size: 9, weight: .black))
            .frame(width: width, height: 28)
            .background(deck.pitchBendDelta < 0 ? accent.opacity(0.35) : bgPanel)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if deck.pitchBendDelta >= 0 { deck.setPitchBend(-0.06) } }
                    .onEnded { _ in deck.setPitchBend(0) }
            )

        Text("►")
            .font(.system(size: 9, weight: .black))
            .frame(width: width, height: 28)
            .background(deck.pitchBendDelta > 0 ? accent.opacity(0.35) : bgPanel)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if deck.pitchBendDelta <= 0 { deck.setPitchBend(0.06) } }
                    .onEnded { _ in deck.setPitchBend(0) }
            )
    }

    private func verticalPitchRail(deck: KongMixDeck, accent: Color) -> some View {
        let pct = Int(((deck.tempoRate - 1.0) * 100.0).rounded())
        return VStack(spacing: 3) {
            Text(pct == 0 ? "0%" : (pct > 0 ? "+\(pct)%" : "\(pct)%"))
                .font(.system(size: 8.5, weight: .black))
                .monospacedDigit()
                .foregroundColor(accent)

            MixVerticalPitchFader(
                rate: Binding(get: { deck.tempoRate }, set: { deck.setTempoRate($0) }),
                accent: accent
            )
            .frame(maxHeight: .infinity)

            Button { deck.setTempoRate(1.0) } label: {
                Text("0")
                    .font(.system(size: 8.5, weight: .black))
                    .frame(width: 26, height: 17)
                    .background(bgPanel)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Button { deck.toggleKeyLock() } label: {
                Text("KEY")
                    .font(.system(size: 7.5, weight: .black))
                    .frame(width: 26, height: 17)
                    .background(deck.keyLock ? emerald.opacity(0.24) : bgPanel)
                    .foregroundColor(deck.keyLock ? emerald : textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .frame(width: 34)
    }

    // =========================================================================
    // CENTER PRO HARDWARE MIXER (Rotary EQ Knobs + Vertical Faders + VU + Crossfader)
    // =========================================================================

    private var landscapeCenterMixer: some View {
        VStack(spacing: 5) {
            // Top Half: Rotary Knobs A | Stereo LED VU + Vertical Faders | Rotary Knobs B
            HStack(spacing: 4) {
                rotaryEQColumn(deck: mixer.deckA, accent: cyanA)

                // Center Vertical Fader A + Stereo LED VU Bridge + Vertical Fader B
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        MixVerticalFader(value: Binding(get: { mixer.deckA.deckGain }, set: { mixer.deckA.setDeckGain($0) }), accent: cyanA)
                        VStack(spacing: 2) {
                            HStack(spacing: 2.5) {
                                verticalLEDMeter(level: mixer.deckA.vuLevel)
                                verticalLEDMeter(level: mixer.deckB.vuLevel)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        MixVerticalFader(value: Binding(get: { mixer.deckB.deckGain }, set: { mixer.deckB.setDeckGain($0) }), accent: crimsonB)
                    }
                    .frame(maxHeight: .infinity)

                    HStack(spacing: 12) {
                        Text("VA").font(.system(size: 8, weight: .black)).foregroundColor(cyanA)
                        Text("VU").font(.system(size: 8, weight: .bold)).foregroundColor(textMuted)
                        Text("VB").font(.system(size: 8, weight: .black)).foregroundColor(crimsonB)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
                .background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 7))

                rotaryEQColumn(deck: mixer.deckB, accent: crimsonB)
            }
            .frame(maxHeight: .infinity)

            // Bottom Authentic DJ Hardware Crossfader + AI Mix Controls
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Button { mixer.setCrossfader(-1.0) } label: {
                        Text("A")
                            .font(.system(size: 9.5, weight: .black))
                            .frame(width: 21, height: 21)
                            .background(mixer.crossfader <= -0.9 ? cyanA : cyanA.opacity(0.18))
                            .foregroundColor(mixer.crossfader <= -0.9 ? .black : cyanA)
                            .clipShape(Circle())
                    }
                    MixHardwareCrossfader(
                        value: Binding(get: { mixer.crossfader }, set: { mixer.setCrossfader($0) }),
                        accentA: cyanA,
                        accentB: crimsonB
                    )
                    Button { mixer.setCrossfader(1.0) } label: {
                        Text("B")
                            .font(.system(size: 9.5, weight: .black))
                            .frame(width: 21, height: 21)
                            .background(mixer.crossfader >= 0.9 ? crimsonB : crimsonB.opacity(0.18))
                            .foregroundColor(mixer.crossfader >= 0.9 ? .black : crimsonB)
                            .clipShape(Circle())
                    }
                }

                HStack(spacing: 3) {
                    Button { mixer.setCrossfader(0) } label: {
                        Text("50/50")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 4)
                            .background(abs(mixer.crossfader) < 0.08 ? Color.white : bgPanel)
                            .foregroundColor(abs(mixer.crossfader) < 0.08 ? .black : .white)
                            .clipShape(Capsule())
                    }

                    // Crossfader Curve Selector (SMOOTH / CUT / BASS SWAP)
                    Menu {
                        ForEach(MixCrossfaderCurve.allCases) { c in
                            Button { mixer.setCrossfaderCurve(c) } label: {
                                Label(c.rawValue, systemImage: mixer.crossfaderCurve == c ? "checkmark" : "slider.horizontal.3")
                            }
                        }
                    } label: {
                        Text(mixer.crossfaderCurve.rawValue)
                            .font(.system(size: 8, weight: .black))
                            .padding(.horizontal, 5).padding(.vertical, 4)
                            .background(mixer.crossfaderCurve == .smooth ? bgPanel : cyanA.opacity(0.22))
                            .foregroundColor(mixer.crossfaderCurve == .smooth ? textMuted : cyanA)
                            .clipShape(Capsule())
                    }

                    Menu {
                        ForEach(MixAutomixStyle.allCases) { st in
                            Button { mixer.automixStyle = st } label: {
                                Label(st.rawValue, systemImage: mixer.automixStyle == st ? "checkmark" : "waveform")
                            }
                        }
                    } label: {
                        Text(mixer.automixStyle.rawValue)
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 4)
                            .background(bgPanel).foregroundColor(textMuted).clipShape(Capsule())
                    }

                    Button { mixer.startAutoCrossfade() } label: {
                        Text(mixer.isAutoMixing ? "STOP" : "AI MIX")
                            .font(.system(size: 8.5, weight: .black))
                            .frame(maxWidth: .infinity).padding(.vertical, 4.5)
                            .background(mixer.isAutoMixing ? amber : amber.opacity(0.26))
                            .foregroundColor(mixer.isAutoMixing ? .black : amber)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(amber.opacity(0.55), lineWidth: 0.7))
                    }

                    Button { mixer.pauseBoth() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 8.5))
                            .padding(.horizontal, 5).padding(.vertical, 4.5)
                            .background(bgPanel).foregroundColor(.white).clipShape(Capsule())
                    }
                }
            }
            .padding(5)
            .background(Color.black.opacity(0.50))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 0.7))
        }
        .padding(7)
        .background(LinearGradient(colors: [bgDeckTop, bgDeck], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.11), lineWidth: 0.9))
    }

    private func rotaryEQColumn(deck: KongMixDeck, accent: Color) -> some View {
        VStack(spacing: 4) {
            MixRotaryKnob(
                label: "HI",
                value: Binding(get: { deck.eqHighDb }, set: { deck.setEQHigh($0) }),
                range: -18...12,
                defaultValue: 0,
                color: emerald,
                isKilled: deck.eqHighDb <= -15,
                onLabelTap: { deck.setEQHigh(deck.eqHighDb <= -15 ? 0 : -18) }
            )
            MixRotaryKnob(
                label: "MID",
                value: Binding(get: { deck.eqMidDb }, set: { deck.setEQMid($0) }),
                range: -18...12,
                defaultValue: 0,
                color: amber,
                isKilled: deck.eqMidDb <= -15,
                onLabelTap: { deck.setEQMid(deck.eqMidDb <= -15 ? 0 : -18) }
            )
            MixRotaryKnob(
                label: "LOW",
                value: Binding(get: { deck.eqLowDb }, set: { deck.setEQLow($0) }),
                range: -18...12,
                defaultValue: 0,
                color: accent,
                isKilled: deck.eqLowDb <= -15,
                onLabelTap: { deck.setEQLow(deck.eqLowDb <= -15 ? 0 : -18) }
            )
            MixRotaryKnob(
                label: deck.filterSweep < -0.05 ? "LPF" : (deck.filterSweep > 0.05 ? "HPF" : "FLT"),
                value: Binding(get: { deck.filterSweep }, set: { deck.setFilterSweep($0) }),
                range: -1...1,
                defaultValue: 0,
                color: amber,
                isKilled: false,
                onLabelTap: { deck.setFilterSweep(0) }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // =========================================================================
    // MARK: - DJ SETLIST / CRATE PANEL (Auto-Preload & Auto-Remove Finished Tracks!)
    // =========================================================================

    private var djCrateFullPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Label("DJ CRATE • ตะกร้าเตรียมเพลง (\(library.crateTracks.count))", systemImage: "tray.full.fill")
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(amber)

                Spacer()

                // Auto-Remove Finished Toggle
                Button {
                    library.autoRemoveFinishedFromCrate.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: library.autoRemoveFinishedFromCrate ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 11))
                        Text("จบแล้วลบทิ้งอัตโนมัติ")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(library.autoRemoveFinishedFromCrate ? emerald.opacity(0.22) : bgPanel)
                    .foregroundColor(library.autoRemoveFinishedFromCrate ? emerald : textMuted)
                    .clipShape(Capsule())
                }

                // Auto-Match BPM Toggle
                Button {
                    library.autoMatchBPM.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: library.autoMatchBPM ? "bolt.fill" : "bolt.slash")
                            .font(.system(size: 10.5))
                        Text("Auto BPM")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(library.autoMatchBPM ? cyanA.opacity(0.22) : bgPanel)
                    .foregroundColor(library.autoMatchBPM ? cyanA : textMuted)
                    .clipShape(Capsule())
                }

                Button {
                    pickerCrateMode = true
                } label: {
                    Label("เพิ่มเพลง", systemImage: "plus.circle.fill")
                        .font(.system(size: 11, weight: .black))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(amber)
                        .foregroundColor(.black)
                        .clipShape(Capsule())
                }

                if !library.crateTracks.isEmpty {
                    Button("ล้างทั้งหมด") {
                        library.clearCrate()
                        mixer.clearAllCrateCaches()
                    }
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(crimsonB)
                }
            }

            if library.crateTracks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 32))
                        .foregroundColor(amber.opacity(0.55))
                    Text("ยังไม่มีเพลงในตะกร้า DJ")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(.white)
                    Text("กด \"เพิ่มเพลง\" เพื่อโหลดไฟล์เสียงเตรียมไว้ล่วงหน้าในเครื่อง (เปิดติดทันที <0.1วิ) พอเล่นจบระบบจะลบไฟล์ทิ้งอัตโนมัติ")
                        .font(.system(size: 11.5))
                        .foregroundColor(textMuted)
                        .multilineTextAlignment(.center)
                    Button { pickerCrateMode = true } label: {
                        Text("+ เลือกเพลงเข้าตะกร้า")
                            .font(.system(size: 12, weight: .black))
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(amber).foregroundColor(.black).clipShape(Capsule())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(library.crateTracks) { item in
                            let onA = mixer.deckA.track?.id == item.id
                            let onB = mixer.deckB.track?.id == item.id
                            let cacheState = mixer.crateCacheStates[item.id] ?? .idle
                            HStack(spacing: 10) {
                                AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                    if case .success(let img) = phase { img.resizable().scaledToFill() }
                                    else { Rectangle().fill(bgPanel) }
                                }
                                .frame(width: 68, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(item.channel.isEmpty ? "YouTube" : item.channel)
                                            .font(.system(size: 10.5))
                                            .foregroundColor(textMuted)
                                            .lineLimit(1)
                                        if let bpm = library.rememberedBPM(for: item.id) {
                                            Text("\(Int(bpm)) BPM")
                                                .font(.system(size: 9.5, weight: .black))
                                                .foregroundColor(emerald)
                                        }
                                        if onA {
                                            Text("ON DECK A").font(.system(size: 8.5, weight: .black)).foregroundColor(cyanA)
                                        } else if onB {
                                            Text("ON DECK B").font(.system(size: 8.5, weight: .black)).foregroundColor(crimsonB)
                                        } else {
                                            crateCacheStatusBadge(status: cacheState, track: item)
                                        }
                                    }
                                }

                                Spacer()

                                Button {
                                    mixer.loadTrack(item, into: .a, library: library)
                                    overlayMode = .decks
                                } label: {
                                    Text("→ A")
                                        .font(.system(size: 11, weight: .black))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(cyanA.opacity(0.22)).foregroundColor(cyanA)
                                        .clipShape(Capsule())
                                }

                                Button {
                                    mixer.loadTrack(item, into: .b, library: library)
                                    overlayMode = .decks
                                } label: {
                                    Text("→ B")
                                        .font(.system(size: 11, weight: .black))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(crimsonB.opacity(0.22)).foregroundColor(crimsonB)
                                        .clipShape(Capsule())
                                }

                                Button {
                                    library.removeFromCrate(videoId: item.id)
                                    mixer.removeCrateCache(videoId: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundColor(textMuted)
                                        .padding(6)
                                }
                            }
                            .padding(8)
                            .background(bgPanel)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(amber.opacity(0.4), lineWidth: 0.9))
    }

    @ViewBuilder
    private func crateCacheStatusBadge(status: CrateCacheStatus, track: MixTrack) -> some View {
        switch status {
        case .loading:
            HStack(spacing: 3) {
                ProgressView().scaleEffect(0.55).tint(amber)
                Text("กำลังโหลด...").font(.system(size: 8.5, weight: .bold)).foregroundColor(amber)
            }
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(amber.opacity(0.14))
            .clipShape(Capsule())
        case .readyLocal:
            Text("พร้อมเล่น ✓")
                .font(.system(size: 8.5, weight: .black))
                .padding(.horizontal, 6).padding(.vertical, 1.5)
                .background(emerald.opacity(0.22))
                .foregroundColor(emerald)
                .clipShape(Capsule())
        case .readyStream:
            Text("สตรีมพร้อม ✓")
                .font(.system(size: 8.5, weight: .black))
                .padding(.horizontal, 6).padding(.vertical, 1.5)
                .background(cyanA.opacity(0.22))
                .foregroundColor(cyanA)
                .clipShape(Capsule())
        case .failed:
            Button {
                mixer.preCacheTrackForCrate(track)
            } label: {
                Text("ลองโหลดใหม่")
                    .font(.system(size: 8.5, weight: .black))
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(crimsonB.opacity(0.22))
                    .foregroundColor(crimsonB)
                    .clipShape(Capsule())
            }
        case .idle:
            Button {
                mixer.preCacheTrackForCrate(track)
            } label: {
                Text("เตรียมไฟล์")
                    .font(.system(size: 8.5, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(Color.white.opacity(0.08))
                    .foregroundColor(textMuted)
                    .clipShape(Capsule())
            }
        }
    }

    // =========================================================================
    // MARK: - PORTRAIT DJAY CONSOLE
    // =========================================================================

    private var portraitDjayConsole: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "dial.high.fill").foregroundColor(cyanA)
                    Text("Kong MIX")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                }
                recToolbarButtons
                Spacer()
                Button {
                    library.rgbWaveformMode.toggle()
                } label: {
                    Text("RGB")
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 6.5).padding(.vertical, 4.5)
                        .background(library.rgbWaveformMode ? LinearGradient(colors: [Color.blue, amber], startPoint: .leading, endPoint: .trailing) : LinearGradient(colors: [bgPanel, bgPanel], startPoint: .leading, endPoint: .trailing))
                        .foregroundColor(library.rgbWaveformMode ? .white : textMuted)
                        .clipShape(Capsule())
                }
                Button { showQuickGuide = true } label: {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(textMuted)
                }
                accountButton
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(LinearGradient(colors: [bgDeckTop, bgDeck], startPoint: .top, endPoint: .bottom))

            HStack(spacing: 6) {
                MixDeckHeaderCard(deck: mixer.deckA, accent: cyanA) { pickerDeck = .a }
                MixDeckHeaderCard(deck: mixer.deckB, accent: crimsonB) { pickerDeck = .b }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
            .background(bgDeck)

            VStack(spacing: 2.5) {
                MixPhaseMeterBar(deckA: mixer.deckA, deckB: mixer.deckB, accentA: cyanA, accentB: crimsonB)
                HStack(spacing: 6) {
                    MixRGBOverviewStrip(deck: mixer.deckA, accent: cyanA, rgbMode: library.rgbWaveformMode)
                    MixRGBOverviewStrip(deck: mixer.deckB, accent: crimsonB, rgbMode: library.rgbWaveformMode)
                }
                MixRGBScrollingWaveform(deckA: mixer.deckA, deckB: mixer.deckB, accentA: cyanA, accentB: crimsonB, rgbMode: library.rgbWaveformMode)
            }
            .padding(4)
            .background(Color.black.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.1), lineWidth: 0.7))
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .background(bgDeck)

            HStack(spacing: 3) {
                ForEach(MixOverlayMode.allCases) { m in
                    let active = (!portraitShowEQ && overlayMode == m)
                    Button {
                        portraitShowEQ = false
                        overlayMode = m
                    } label: {
                        Text(m == .crate && !library.crateTracks.isEmpty ? "Crate \(library.crateTracks.count)" : m.rawValue)
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? Color.white : Color.clear)
                            .foregroundColor(active ? .black : Color(white: 0.72))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
                Button { portraitShowEQ.toggle() } label: {
                    Text("EQ")
                        .font(.system(size: 10, weight: .black))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(portraitShowEQ ? amber : amber.opacity(0.18))
                        .foregroundColor(portraitShowEQ ? .black : amber)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.1), lineWidth: 0.7))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    if portraitShowEQ {
                        HStack(spacing: 8) {
                            rotaryEQColumn(deck: mixer.deckA, accent: cyanA)
                                .padding(8).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                            HStack(spacing: 5) {
                                MixVerticalFader(value: Binding(get: { mixer.deckA.deckGain }, set: { mixer.deckA.setDeckGain($0) }), accent: cyanA)
                                verticalLEDMeter(level: mixer.deckA.vuLevel)
                                verticalLEDMeter(level: mixer.deckB.vuLevel)
                                MixVerticalFader(value: Binding(get: { mixer.deckB.deckGain }, set: { mixer.deckB.setDeckGain($0) }), accent: crimsonB)
                            }
                            .frame(height: 220)
                            .padding(8).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                            rotaryEQColumn(deck: mixer.deckB, accent: crimsonB)
                                .padding(8).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    } else if overlayMode == .crate {
                        djCrateFullPanel.frame(minHeight: 300)
                    } else if overlayMode == .decks {
                        HStack(spacing: 8) {
                            landscapeDeckColumn(deck: mixer.deckA, otherDeck: mixer.deckB, accent: cyanA, platterSize: 118, isCompact: true) { pickerDeck = .a }
                            landscapeDeckColumn(deck: mixer.deckB, otherDeck: mixer.deckA, accent: crimsonB, platterSize: 118, isCompact: true) { pickerDeck = .b }
                        }
                    } else if overlayMode == .stems {
                        MixStemsPanel(deck: mixer.deckA, accent: cyanA)
                            .frame(height: 145)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                        MixStemsPanel(deck: mixer.deckB, accent: crimsonB)
                            .frame(height: 145)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if overlayMode == .pads {
                        deckPerformancePadsPanel(deck: mixer.deckA, accent: cyanA)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                        deckPerformancePadsPanel(deck: mixer.deckB, accent: crimsonB)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if overlayMode == .xyfx {
                        HStack(spacing: 8) {
                            Button("DECK A FX") { fxTargetDeck = .a }
                                .font(.system(size: 11, weight: .black))
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(fxTargetDeck == .a ? cyanA.opacity(0.25) : bgPanel)
                                .foregroundColor(fxTargetDeck == .a ? cyanA : textMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Button("DECK B FX") { fxTargetDeck = .b }
                                .font(.system(size: 11, weight: .black))
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(fxTargetDeck == .b ? crimsonB.opacity(0.25) : bgPanel)
                                .foregroundColor(fxTargetDeck == .b ? crimsonB : textMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        deckXYFXPanel(deck: fxTargetDeck == .a ? mixer.deckA : mixer.deckB, accent: fxTargetDeck == .a ? cyanA : crimsonB)
                            .frame(height: 195)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        deckHalfSamplerPanel(isDeckA: true)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                        deckHalfSamplerPanel(isDeckA: false)
                            .padding(10).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }

            // Pinned Bottom Hardware Crossfader Dock
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Button { mixer.setCrossfader(-1) } label: {
                        Text("A")
                            .font(.system(size: 11, weight: .black))
                            .frame(width: 26, height: 26)
                            .background(mixer.crossfader <= -0.9 ? cyanA : cyanA.opacity(0.2))
                            .foregroundColor(mixer.crossfader <= -0.9 ? .black : cyanA)
                            .clipShape(Circle())
                    }
                    MixHardwareCrossfader(
                        value: Binding(get: { mixer.crossfader }, set: { mixer.setCrossfader($0) }),
                        accentA: cyanA,
                        accentB: crimsonB
                    )
                    Button { mixer.setCrossfader(1) } label: {
                        Text("B")
                            .font(.system(size: 11, weight: .black))
                            .frame(width: 26, height: 26)
                            .background(mixer.crossfader >= 0.9 ? crimsonB : crimsonB.opacity(0.2))
                            .foregroundColor(mixer.crossfader >= 0.9 ? .black : crimsonB)
                            .clipShape(Circle())
                    }
                }
                HStack(spacing: 5) {
                    Button("50/50") { mixer.setCrossfader(0) }
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(abs(mixer.crossfader) < 0.08 ? Color.white : bgPanel)
                        .foregroundColor(abs(mixer.crossfader) < 0.08 ? .black : .white)
                        .clipShape(Capsule())
                    Menu {
                        ForEach(MixCrossfaderCurve.allCases) { c in
                            Button(c.rawValue) { mixer.setCrossfaderCurve(c) }
                        }
                    } label: {
                        Text(mixer.crossfaderCurve.rawValue)
                            .font(.system(size: 10, weight: .black))
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(mixer.crossfaderCurve == .smooth ? bgPanel : cyanA.opacity(0.22))
                            .foregroundColor(mixer.crossfaderCurve == .smooth ? textMuted : cyanA)
                            .clipShape(Capsule())
                    }
                    Menu {
                        ForEach(MixAutomixStyle.allCases) { st in
                            Button(st.rawValue) { mixer.automixStyle = st }
                        }
                    } label: {
                        Text(mixer.automixStyle.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(bgPanel).foregroundColor(textMuted).clipShape(Capsule())
                    }
                    Button { mixer.startAutoCrossfade() } label: {
                        Text(mixer.isAutoMixing ? "STOP" : "AI MIX")
                            .font(.system(size: 10.5, weight: .black))
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(mixer.isAutoMixing ? amber : amber.opacity(0.24))
                            .foregroundColor(mixer.isAutoMixing ? .black : amber)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(amber.opacity(0.55), lineWidth: 0.7))
                    }
                    Button { mixer.pauseBoth() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11))
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(bgPanel).foregroundColor(.white).clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(LinearGradient(colors: [bgDeckTop, bgDeck], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.8) }
        }
    }

    // =========================================================================
    // MARK: - Shared Performance Panels (Hot Cues / Loops / 3-Mode XY FX / Sampler)
    // =========================================================================

    private func deckPerformancePadsPanel(deck: KongMixDeck, accent: Color) -> some View {
        MixPerformancePadsView(deck: deck, accent: accent, bgPanel: bgPanel, border: border, amber: amber, crimsonB: crimsonB, textMuted: textMuted)
    }

    private func deckXYFXPanel(deck: KongMixDeck, accent: Color) -> some View {
        MixXYFXPadView(deck: deck, accent: accent, bgPanel: bgPanel, border: border, amber: amber, textMuted: textMuted)
    }

    private func deckHalfSamplerPanel(isDeckA: Bool) -> some View {
        let pads = isDeckA ? Array(MixSamplerPad.allCases.prefix(4)) : Array(MixSamplerPad.allCases.suffix(4))
        let cols: [Color] = isDeckA ? [crimsonB, cyanA, amber, purple] : [emerald, cyanA, amber, crimsonB]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(Array(pads.enumerated()), id: \.element.id) { idx, pad in
                let col = cols[idx % cols.count]
                Button { mixer.triggerSample(pad) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: pad.icon).font(.system(size: 16, weight: .bold)).foregroundColor(col)
                        Text(pad.rawValue).font(.system(size: 10, weight: .black)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(bgPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(col.opacity(0.6), lineWidth: 1))
                }
            }
        }
    }

    private func verticalLEDMeter(level: Double) -> some View {
        VStack(spacing: 2) {
            ForEach((0..<14).reversed(), id: \.self) { idx in
                let lit = level >= Double(idx + 1) / 14.0
                let c: Color = idx >= 11 ? .red : (idx >= 8 ? amber : emerald)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(lit ? c : Color.white.opacity(0.08))
                    .frame(width: 7)
            }
        }
    }

    private var accountButton: some View {
        Button {
            if auth.isSignedIn { showSignOutConfirm = true }
            else { auth.showLoginSheet = true }
        } label: {
            if auth.isSignedIn {
                Image(systemName: "person.crop.circle.fill.badge.checkmark")
                    .font(.system(size: 17))
                    .foregroundColor(emerald)
            } else {
                HStack(spacing: 3) {
                    Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 10.5))
                    Text("Login").font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 7).padding(.vertical, 5)
                .background(bgPanel).foregroundColor(.white).clipShape(Capsule())
                .overlay(Capsule().stroke(border, lineWidth: 0.7))
            }
        }
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let t = Int(sec)
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

private struct MixPickerItem: Identifiable {
    let deckId: MixDeckID?
    var id: String { deckId?.rawValue ?? "CRATE" }
}

// MARK: - Pioneer rekordbox 8 Hot Cues + Auto Beat Loop (÷2 / ×2) + Beat Jump Panel

private struct MixPerformancePadsView: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let bgPanel: Color
    let border: Color
    let amber: Color
    let crimsonB: Color
    let textMuted: Color

    @State private var subTab: Int = 0 // 0 = 8 HOT CUES, 1 = LOOP & BEAT JUMP

    private func fmt(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let t = Int(sec)
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    var body: some View {
        let loopList: [(String, Double)] = [("1/4", 0.25), ("1/2", 0.5), ("1B", 1), ("2B", 2), ("4B", 4), ("8B", 8)]
        let jumps: [(String, Double)] = [("-4B", -4), ("-1B", -1), ("+1B", 1), ("+4B", 4)]

        return VStack(spacing: 5) {
            HStack(spacing: 4) {
                Button { subTab = 0 } label: {
                    Text("8 HOT CUES")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(subTab == 0 ? accent : bgPanel)
                        .foregroundColor(subTab == 0 ? .black : textMuted)
                        .clipShape(Capsule())
                }
                Button { subTab = 1 } label: {
                    Text("LOOP & JUMP")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(subTab == 1 ? amber : bgPanel)
                        .foregroundColor(subTab == 1 ? .black : textMuted)
                        .clipShape(Capsule())
                }
                Spacer()
                if deck.loopActive {
                    Button("÷2") { deck.halveLoop() }
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(amber.opacity(0.22)).foregroundColor(amber).clipShape(Capsule())
                    Button("×2") { deck.doubleLoop() }
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(amber.opacity(0.22)).foregroundColor(amber).clipShape(Capsule())
                    Button("EXIT") { deck.clearLoop() }
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(crimsonB.opacity(0.24)).foregroundColor(crimsonB).clipShape(Capsule())
                }
            }

            if subTab == 0 {
                // 2x4 Color-Coded rekordbox Hot Cue Grid (Tap to set/jump, Long-press to clear)
                VStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { rowIdx in
                        HStack(spacing: 5) {
                            ForEach(0..<4, id: \.self) { colIdx in
                                let i = rowIdx * 4 + colIdx
                                let saved = (i < deck.hotCues.count) ? deck.hotCues[i] : nil
                                let col = MixCuePalette.colors[i % MixCuePalette.colors.count]
                                Button {
                                    deck.triggerHotCue(index: i)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    VStack(spacing: 1.5) {
                                        Text("C\(i + 1)").font(.system(size: 10.5, weight: .black))
                                        Text(saved != nil ? fmt(saved!) : "SET")
                                            .font(.system(size: 8, weight: .semibold)).monospacedDigit()
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .padding(.vertical, 6)
                                    .background(saved != nil ? col.opacity(0.28) : bgPanel)
                                    .foregroundColor(saved != nil ? col : textMuted)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(saved != nil ? col : border, lineWidth: 1))
                                }
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in deck.clearHotCue(index: i) })
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                // Quantized Auto Loops + Beat Jump (-4B / -1B / +1B / +4B)
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        ForEach(loopList, id: \.0) { label, b in
                            let active = deck.loopActive && abs(deck.loopBeats - b) < 0.05
                            Button {
                                deck.toggleBeatLoop(beats: b)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                VStack(spacing: 1.5) {
                                    Image(systemName: "repeat").font(.system(size: 9, weight: .bold))
                                    Text(label).font(.system(size: 9.5, weight: .black))
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.vertical, 6)
                                .background(active ? amber : bgPanel)
                                .foregroundColor(active ? .black : .white)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? amber : border, lineWidth: 1))
                            }
                        }
                    }

                    HStack(spacing: 5) {
                        ForEach(jumps, id: \.0) { label, b in
                            Button {
                                deck.beatJump(beats: b)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                VStack(spacing: 1.5) {
                                    Image(systemName: b < 0 ? "gobackward" : "goforward").font(.system(size: 9.5, weight: .bold))
                                    Text("JUMP \(label)").font(.system(size: 9, weight: .black))
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.vertical, 6)
                                .background(accent.opacity(0.14))
                                .foregroundColor(accent)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.45), lineWidth: 0.9))
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Lag-Free Dedicated Touch XY FX Pad + edjing Mix 1-Tap Instant Club FX!

private struct MixXYFXPadView: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let bgPanel: Color
    let border: Color
    let amber: Color
    let textMuted: Color

    @State private var holdMode: Bool = false
    @State private var localX: Double = 0.5
    @State private var localY: Double = 0.0
    @State private var isTouching: Bool = false

    private var active: Bool { isTouching || (holdMode && deck.fxEnabled) }

    private var echoBeatLabel: String {
        let labels = ["1/4 BEAT", "1/2 BEAT", "3/4 BEAT", "1 BEAT"]
        let idx = min(labels.count - 1, max(0, Int(localX * Double(labels.count))))
        return labels[idx]
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(MixFXType.allCases) { t in
                            let sel = (deck.fxType == t)
                            Button { deck.setFXType(t) } label: {
                                Text(t.rawValue)
                                    .font(.system(size: 9, weight: .black))
                                    .padding(.horizontal, 7).padding(.vertical, 3.5)
                                    .background(sel ? accent : bgPanel)
                                    .foregroundColor(sel ? .black : textMuted)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
                if deck.fxEnabled || deck.activeInstantFX != nil {
                    Button {
                        holdMode = false
                        isTouching = false
                        deck.setXYFX(enabled: false, x: localX, y: 0)
                        deck.setInstantFX(nil)
                    } label: {
                        Text("OFF")
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 6.5).padding(.vertical, 3.5)
                            .background(Color.red.opacity(0.28))
                            .foregroundColor(.red)
                            .clipShape(Capsule())
                    }
                }
                Button {
                    holdMode.toggle()
                    if !holdMode {
                        isTouching = false
                        deck.setXYFX(enabled: false, x: localX, y: 0)
                    }
                } label: {
                    Text("HOLD")
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 6.5).padding(.vertical, 3.5)
                        .background(holdMode ? amber : bgPanel)
                        .foregroundColor(holdMode ? .black : textMuted)
                        .clipShape(Capsule())
                }
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let h = max(1, geo.size.height)
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: [bgPanel, accent.opacity(active ? 0.30 : 0.08)], startPoint: .bottomLeading, endPoint: .topTrailing))

                    Path { p in
                        for i in 1..<4 {
                            let x = w * CGFloat(i) / 4
                            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                        }
                        for j in 1..<3 {
                            let y = h * CGFloat(j) / 3
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y))
                        }
                    }
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.7)

                    if active {
                        let px = CGFloat(localX) * w
                        let py = CGFloat(1.0 - localY) * h
                        Circle().fill(accent.opacity(0.32)).frame(width: 48, height: 48).position(x: px, y: py)
                        Circle().fill(accent).frame(width: 18, height: 18).overlay(Circle().stroke(.white, lineWidth: 2)).position(x: px, y: py)
                        VStack {
                            HStack {
                                Text(deck.fxType == .echo ? "\(echoBeatLabel) • \(Int(localY * 100))%" : "\(deck.fxType.rawValue.uppercased()) • \(Int(localY * 100))%")
                                    .font(.system(size: 9.5, weight: .black))
                                    .monospacedDigit()
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(Color.black.opacity(0.75))
                                    .foregroundColor(accent)
                                    .clipShape(Capsule())
                                Spacer()
                            }
                            Spacer()
                        }
                        .padding(6)
                        .allowsHitTesting(false)
                    } else {
                        VStack(spacing: 2) {
                            Text(deck.fxType.rawValue.uppercased())
                                .font(.system(size: 11, weight: .black))
                                .foregroundColor(accent.opacity(0.85))
                            Text(deck.fxType.subtitle)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(textMuted)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? accent : border, lineWidth: 1.1))
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { val in
                            let nx = max(0, min(1, Double(val.location.x / w)))
                            let ny = max(0, min(1, Double(1.0 - val.location.y / h)))
                            isTouching = true
                            localX = nx
                            localY = ny
                            deck.setXYFX(enabled: true, x: nx, y: ny)
                        }
                        .onEnded { _ in
                            isTouching = false
                            if !holdMode {
                                localY = 0
                                deck.setXYFX(enabled: false, x: localX, y: 0)
                            }
                        }
                )
            }

            // edjing Mix 1-Tap Instant Club FX Strip!
            HStack(spacing: 4) {
                ForEach(MixInstantFX.allCases) { fx in
                    let on = (deck.activeInstantFX == fx)
                    Button {
                        deck.toggleInstantFX(fx)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } label: {
                        Text(fx.rawValue)
                            .font(.system(size: 8.5, weight: .black))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(on ? amber : bgPanel)
                            .foregroundColor(on ? .black : .white)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? amber : border, lineWidth: 0.9))
                    }
                }
            }
        }
        .onDisappear {
            if !holdMode && deck.fxEnabled {
                isTouching = false
                deck.setXYFX(enabled: false, x: localX, y: 0)
            }
        }
    }
}

// MARK: - Silky-Smooth Hardware Rotary Knob (Global-Space Drag + Center-0 Detent + Haptic + Floating Readout + No Tap-Conflict!)

private struct MixRotaryKnob: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let color: Color
    let isKilled: Bool
    let onLabelTap: () -> Void

    @State private var dragStartVal: Double? = nil
    @State private var isDragging: Bool = false
    @State private var lastTapTime: Date = .distantPast
    @State private var wasAtCenter: Bool = true

    private var normalized: Double {
        (value - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound)
    }

    private var defaultNormalized: Double {
        (defaultValue - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound)
    }

    private var liveReadout: String {
        if range.upperBound <= 1.1 && range.lowerBound >= -1.1 {
            if value < -0.05 { return "LPF \(Int(abs(value) * 100))%" }
            if value > 0.05 { return "HPF \(Int(value * 100))%" }
            return "OFF"
        }
        let r = Int(value.rounded())
        return r > 0 ? "+\(r)dB" : "\(r)dB"
    }

    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                // Background track arc (-135° to +135° = 0.75 of circle)
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: isDragging ? 4.2 : 3.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .frame(width: 36, height: 36)

                // Active value arc from defaultValue (center 0) or from bottom
                let startTrim = min(defaultNormalized, normalized) * 0.75
                let endTrim = max(defaultNormalized, normalized) * 0.75
                Circle()
                    .trim(from: CGFloat(startTrim), to: CGFloat(max(startTrim + 0.015, endTrim)))
                    .stroke(isKilled ? Color.red : color, style: StrokeStyle(lineWidth: isDragging ? 4.4 : 3.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .frame(width: 36, height: 36)

                // Metallic brushed knob cap + indicator line
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: isDragging ? 0.28 : 0.21), Color(white: 0.11)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 16
                        )
                    )
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(isDragging ? color : Color.white.opacity(0.22), lineWidth: isDragging ? 1.4 : 0.8))

                RoundedRectangle(cornerRadius: 1)
                    .fill(isKilled ? Color.red : .white)
                    .frame(width: 2.5, height: 10)
                    .offset(y: -6.5)
                    .rotationEffect(.degrees(-135 + normalized * 270))

                // Floating live readout pill while turning
                if isDragging {
                    Text(liveReadout)
                        .font(.system(size: 8.5, weight: .black))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.92))
                        .foregroundColor(color)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(color.opacity(0.8), lineWidth: 0.8))
                        .offset(y: -25)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(isDragging ? 1.12 : 1.0)
            .animation(.easeOut(duration: 0.1), value: isDragging)
            .frame(minWidth: 46, minHeight: 38)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { g in
                        if dragStartVal == nil {
                            dragStartVal = value
                            wasAtCenter = abs(value - defaultValue) < (range.upperBound - range.lowerBound) * 0.03
                        }
                        let dist = hypot(g.translation.width, g.translation.height)
                        if dist > 2.5 { isDragging = true }

                        let span = range.upperBound - range.lowerBound
                        // Respond smoothly to BOTH vertical (up/down) and horizontal (right/left) thumb movement!
                        let combinedPx = Double(-g.translation.height + g.translation.width * 0.55)
                        var next = (dragStartVal ?? value) + (combinedPx / 135.0) * span
                        next = max(range.lowerBound, min(range.upperBound, next))

                        // Subtle magnetic center-zero detent with haptic tick
                        let snapZone = span * 0.032
                        if abs(next - defaultValue) <= snapZone {
                            next = defaultValue
                            if !wasAtCenter {
                                wasAtCenter = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        } else {
                            wasAtCenter = false
                        }
                        value = next
                    }
                    .onEnded { g in
                        let dist = hypot(g.translation.width, g.translation.height)
                        if dist < 6.0 {
                            let now = Date()
                            if now.timeIntervalSince(lastTapTime) < 0.34 {
                                value = defaultValue
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                lastTapTime = .distantPast
                            } else {
                                lastTapTime = now
                            }
                        }
                        dragStartVal = nil
                        isDragging = false
                    }
            )

            Button(action: onLabelTap) {
                Text(isKilled ? "KILL" : label)
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(isKilled ? .red : color)
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Silky-Smooth Vertical Channel Volume Fader

private struct MixVerticalFader: View {
    @Binding var value: Double
    let accent: Color

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let h = max(1, geo.size.height)
            let clamped = max(0, min(1, value))
            let thumbY = CGFloat(1.0 - clamped) * (h - 18) + 9
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 5)
                VStack {
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(accent)
                        .frame(width: 5, height: max(4, CGFloat(clamped) * h))
                }
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(Color.white)
                    .frame(width: 24, height: 15)
                    .overlay(Rectangle().fill(accent).frame(width: 16, height: 2.5))
                    .shadow(color: isDragging ? accent.opacity(0.7) : .black.opacity(0.5), radius: isDragging ? 5 : 2)
                    .position(x: geo.size.width / 2, y: thumbY)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { val in
                        isDragging = true
                        let ratio = 1.0 - Double((val.location.y - 9) / max(1, h - 18))
                        value = max(0, min(1, ratio))
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(width: 26)
    }
}

// MARK: - Silky-Smooth Hardware Vertical Pitch / Tempo Fader (With Center 0% Snap + Haptic)

private struct MixVerticalPitchFader: View {
    @Binding var rate: Double // 0.75 ... 1.25
    let accent: Color

    @State private var isDragging = false
    @State private var atCenter = true

    var body: some View {
        GeometryReader { geo in
            let h = max(1, geo.size.height)
            let norm = max(0, min(1, (rate - 0.75) / 0.5))
            let thumbY = CGFloat(1.0 - norm) * (h - 18) + 9
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 4)
                // Center 0% tick mark
                Rectangle()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 14, height: 1.5)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white)
                    .frame(width: 24, height: 14)
                    .overlay(Rectangle().fill(accent).frame(width: 16, height: 2.5))
                    .shadow(color: isDragging ? accent.opacity(0.7) : .black.opacity(0.45), radius: isDragging ? 5 : 2)
                    .position(x: geo.size.width / 2, y: thumbY)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { val in
                        isDragging = true
                        let ratio = max(0, min(1, 1.0 - Double((val.location.y - 9) / max(1, h - 18))))
                        var next = 0.75 + ratio * 0.5
                        if abs(next - 1.0) <= 0.015 {
                            next = 1.0
                            if !atCenter {
                                atCenter = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        } else {
                            atCenter = false
                        }
                        rate = next
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(width: 30)
    }
}

// MARK: - Track Picker Sheet (Load Directly OR "+ ตะกร้า" into Auto-Consume Crate!)

private struct KongMixTrackPickerSheet: View {
    let deckId: MixDeckID? // nil = adding to Crate directly
    @ObservedObject var library: MixLibraryStore
    @ObservedObject var auth: KongMixAuthService
    let onLoadDeck: (MixTrack, MixDeckID) -> Void
    let onAddCrate: (MixTrack) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var results: [MixTrack] = []
    @State private var isLoading = false
    @State private var tab = 0 // 0=ค้นหา/แนะนำ, 1=ประวัติ YouTube, 2=ที่ถูกใจ, 3=ตะกร้า DJ, 4=ล่าสุด

    private let bgDark = Color(red: 11/255, green: 12/255, blue: 16/255)
    private let bgCard = Color(red: 22/255, green: 24/255, blue: 31/255)
    private let bgChip = Color(red: 36/255, green: 39/255, blue: 48/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let crimsonB = Color(red: 255/255, green: 45/255, blue: 85/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 155/255, green: 160/255, blue: 172/255)

    private var accent: Color {
        guard let d = deckId else { return amber }
        return d == .a ? cyanA : crimsonB
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(deckId != nil ? "โหลดเพลงเข้า DECK \(deckId!.rawValue)" : "เพิ่มเพลงเข้าตะกร้า DJ (Crate)")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(accent)
                Spacer()
                Button("ปิด") { dismiss() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(textMuted)
            }
            .padding(14)

            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(textMuted)
                    TextField("ค้นหาเพลง EDM / รีมิกซ์ / วางลิงก์ YouTube...", text: $searchText)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit { runSearch() }
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(bgChip)
                .clipShape(Capsule())

                Button("ค้นหา") { runSearch() }
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(accent)
                    .foregroundColor(.black)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    tabBtn("แนะนำ / ค้นหา", idx: 0)
                    if auth.isSignedIn {
                        tabBtn("ประวัติ YouTube", idx: 1)
                        tabBtn("ที่ถูกใจ YouTube", idx: 2)
                    }
                    tabBtn("ตะกร้า DJ (\(library.crateTracks.count))", idx: 3)
                    tabBtn("ล่าสุดในแอป", idx: 4)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    if tab == 3 {
                        if library.crateTracks.isEmpty {
                            Text("ยังไม่มีเพลงในตะกร้า กดปุ่ม \"+ ตะกร้า\" จากรายการค้นหาเพื่อเตรียมเพลง")
                                .font(.system(size: 12.5)).foregroundColor(textMuted).padding(.vertical, 40)
                        } else {
                            ForEach(library.crateTracks) { row($0) }
                        }
                    } else if tab == 4 {
                        if library.recentTracks.isEmpty {
                            Text("ยังไม่มีประวัติใน Kong MIX").font(.system(size: 12.5)).foregroundColor(textMuted).padding(.vertical, 40)
                        } else {
                            ForEach(library.recentTracks) { row($0) }
                        }
                    } else if isLoading {
                        ProgressView().tint(accent).padding(.vertical, 40)
                    } else {
                        ForEach(results) { row($0) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .background(bgDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            if results.isEmpty { loadTab(0) }
        }
    }

    private func tabBtn(_ title: String, idx: Int) -> some View {
        Button {
            tab = idx
            if idx <= 2 { loadTab(idx) }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(tab == idx ? accent.opacity(0.24) : bgChip)
                .foregroundColor(tab == idx ? accent : .white)
                .clipShape(Capsule())
        }
    }

    private func row(_ item: MixTrack) -> some View {
        let inCrate = library.isInCrate(item.id)
        return HStack(spacing: 10) {
            Button {
                if let d = deckId {
                    onLoadDeck(item, d)
                    dismiss()
                } else {
                    onAddCrate(item)
                }
            } label: {
                HStack(spacing: 10) {
                    AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                        if case .success(let img) = phase { img.resizable().scaledToFill() }
                        else { Rectangle().fill(bgChip) }
                    }
                    .frame(width: 78, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(item.channel.isEmpty ? "YouTube" : item.channel)
                                .font(.system(size: 10.5))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                            if let bpm = library.rememberedBPM(for: item.id) {
                                Text("\(Int(bpm)) BPM")
                                    .font(.system(size: 9.5, weight: .black))
                                    .foregroundColor(Color(red: 52/255, green: 211/255, blue: 153/255))
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
            }

            Button {
                onAddCrate(item)
            } label: {
                Text(inCrate ? "ในตะกร้า ✓" : "+ ตะกร้า")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(inCrate ? amber.opacity(0.28) : bgChip)
                    .foregroundColor(inCrate ? amber : .white)
                    .clipShape(Capsule())
            }

            if let d = deckId {
                Button {
                    onLoadDeck(item, d)
                    dismiss()
                } label: {
                    Text("→ \(d.rawValue)")
                        .font(.system(size: 11, weight: .black))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(accent.opacity(0.22))
                        .foregroundColor(accent)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(8)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func loadTab(_ idx: Int) {
        isLoading = true
        Task {
            if idx == 1 && auth.isSignedIn {
                results = (try? await KongMixSearchService.fetchBrowseFeed(browseId: "FEhistory")) ?? []
            } else if idx == 2 && auth.isSignedIn {
                results = (try? await KongMixSearchService.fetchBrowseFeed(browseId: "VLLL")) ?? []
            } else if auth.isSignedIn, let yt = try? await KongMixSearchService.fetchBrowseFeed(browseId: "FEwhat_to_watch"), !yt.isEmpty {
                results = yt
            } else {
                results = (try? await KongMixSearchService.search(query: "edm remix club dj mix 2026")) ?? []
            }
            isLoading = false
        }
    }

    private func runSearch() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        tab = 0
        isLoading = true
        Task {
            if let vid = KongMixSearchService.extractVideoId(from: q) {
                let t = MixTrack(id: vid, title: "YouTube Track", channel: "YouTube")
                if let d = deckId {
                    onLoadDeck(t, d)
                    dismiss()
                } else {
                    onAddCrate(t)
                }
                return
            }
            results = (try? await KongMixSearchService.search(query: q)) ?? []
            isLoading = false
        }
    }
}
