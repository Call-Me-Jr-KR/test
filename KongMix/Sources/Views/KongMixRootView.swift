import SwiftUI

private enum MixOverlayMode: String, CaseIterable, Identifiable {
    case decks = "Turntables"
    case pads = "Cues / Loop"
    case xyfx = "Touch FX"
    case sampler = "Sampler"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .decks: return "opticaldisc.fill"
        case .pads: return "square.grid.2x2.fill"
        case .xyfx: return "hand.draw.fill"
        case .sampler: return "waveform.badge.plus"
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
    @State private var fxTargetDeck: MixDeckID = .a
    @State private var fxHold: Bool = false
    @State private var showSignOutConfirm: Bool = false

    private let bgDark = Color(red: 9/255, green: 10/255, blue: 13/255)
    private let bgDeck = Color(red: 18/255, green: 19/255, blue: 25/255)
    private let bgPanel = Color(red: 26/255, green: 28/255, blue: 37/255)
    private let border = Color(red: 46/255, green: 50/255, blue: 64/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let crimsonB = Color(red: 255/255, green: 45/255, blue: 85/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let purple = Color(red: 168/255, green: 85/255, blue: 247/255)
    private let textMuted = Color(red: 150/255, green: 155/255, blue: 170/255)

    var body: some View {
        ZStack {
            // Single shared WKWebView mounted behind dark console background so both Deck A & B play simultaneously!
            KongMixWebHostView(webView: mixer.host.webView)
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
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(bgPanel.opacity(0.95))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(cyanA.opacity(0.65), lineWidth: 1))
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
                        .padding(.bottom, 18)
                }
                .allowsHitTesting(false)
            }
        }
        .sheet(item: Binding(
            get: { pickerDeck.map { MixPickerItem(deckId: $0) } },
            set: { pickerDeck = $0?.deckId }
        )) { item in
            KongMixTrackPickerSheet(
                deckId: item.deckId,
                library: library,
                auth: auth,
                onSelect: { track in
                    library.record(track)
                    if item.deckId == .a {
                        mixer.deckA.loadTrack(track, autoPlay: false)
                    } else {
                        mixer.deckB.loadTrack(track, autoPlay: false)
                    }
                    mixer.showToast("โหลดเข้า Deck \(item.deckId.rawValue): \(track.title.prefix(24))")
                }
            )
        }
        .sheet(isPresented: $auth.showLoginSheet) {
            KongMixLoginSheet(auth: auth, mixer: mixer)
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
    // MARK: - LANDSCAPE DJAY PRO CONSOLE (Authentic 3-Column Hardware Layout!)
    // =========================================================================

    private func landscapeDjayConsole(size: CGSize) -> some View {
        let platterSize = min(max(118, size.height * 0.44), 210)
        return VStack(spacing: 4) {
            // 1. Ultra-Slim Top Pro Toolbar
            landscapeTopToolbar

            // 2. Full-Width Parallel Stacked Waveforms (Deck A Cyan over Deck B Crimson)
            VStack(spacing: 2) {
                MixWaveformRow(deck: mixer.deckA, accent: cyanA, hotCueColors: [cyanA, emerald, amber, purple])
                MixWaveformRow(deck: mixer.deckB, accent: crimsonB, hotCueColors: [crimsonB, emerald, amber, purple])
            }
            .padding(.horizontal, 8)

            // 3. Main 3-Column djay Pro Body: [DECK A] | [CENTER PRO MIXER] | [DECK B]
            HStack(spacing: 6) {
                // LEFT COLUMN: DECK A
                landscapeDeckColumn(deck: mixer.deckA, otherDeck: mixer.deckB, accent: cyanA, platterSize: platterSize) {
                    pickerDeck = .a
                }

                // CENTER COLUMN: PRO HARDWARE MIXER (Dual 3-Band EQ + Filter + Stereo VU + Channel Vol + Crossfader)
                landscapeCenterMixer
                    .frame(width: min(max(220, size.width * 0.31), 300))

                // RIGHT COLUMN: DECK B
                landscapeDeckColumn(deck: mixer.deckB, otherDeck: mixer.deckA, accent: crimsonB, platterSize: platterSize) {
                    pickerDeck = .b
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .frame(maxHeight: .infinity)
        }
    }

    private var landscapeTopToolbar: some View {
        HStack(spacing: 6) {
            // Brand Badge
            HStack(spacing: 5) {
                Image(systemName: "dial.high.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(cyanA)
                Text("Kong MIX")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundColor(.white)
            }
            .padding(.trailing, 4)

            // Deck A Track Title Pill
            compactTrackPill(deck: mixer.deckA, accent: cyanA) { pickerDeck = .a }

            // Center Mode Switcher (Turntables | Cues/Loop | Touch FX | Sampler)
            HStack(spacing: 3) {
                ForEach(MixOverlayMode.allCases) { m in
                    let active = (overlayMode == m)
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) { overlayMode = m }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: m.icon).font(.system(size: 10, weight: .bold))
                            Text(m.rawValue).font(.system(size: 10, weight: .bold)).lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(active ? Color.white : bgPanel)
                        .foregroundColor(active ? .black : textMuted)
                        .clipShape(Capsule())
                    }
                }
            }

            // Deck B Track Title Pill
            compactTrackPill(deck: mixer.deckB, accent: crimsonB) { pickerDeck = .b }

            // Google Login / Account Button
            accountButton
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .background(bgDeck)
    }

    private func compactTrackPill(deck: KongMixDeck, accent: Color, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                Text(deck.deckId.rawValue)
                    .font(.system(size: 10, weight: .black))
                    .frame(width: 18, height: 18)
                    .background(accent)
                    .foregroundColor(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text(deck.track?.title ?? "เลือกเพลง...")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(deck.track == nil ? textMuted : .white)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(String(format: "%.0f", deck.effectiveBPM))
                    .font(.system(size: 10, weight: .heavy))
                    .monospacedDigit()
                    .foregroundColor(accent)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(bgPanel)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(deck.isPlaying ? accent.opacity(0.7) : border, lineWidth: 0.8))
        }
    }

    private func landscapeDeckColumn(
        deck: KongMixDeck,
        otherDeck: KongMixDeck,
        accent: Color,
        platterSize: CGFloat,
        onPick: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 6) {
            // Main Visual Area switches cleanly between Turntable, Hot Cues/Loop, Touch XY FX, or Sampler!
            Group {
                switch overlayMode {
                case .decks:
                    HStack(spacing: 6) {
                        if deck.deckId == .a {
                            verticalPitchRail(deck: deck, accent: accent)
                        }
                        MixVinylPlatter(deck: deck, accent: accent, size: platterSize, onEmptyTap: onPick)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if deck.deckId == .b {
                            verticalPitchRail(deck: deck, accent: accent)
                        }
                    }

                case .pads:
                    deckPerformancePadsPanel(deck: deck, accent: accent)

                case .xyfx:
                    deckXYFXPanel(deck: deck, accent: accent)

                case .sampler:
                    deckHalfSamplerPanel(isDeckA: deck.deckId == .a)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Transport Strip (Always accessible: PLAY, CUE, SYNC, TAP, Nudge)
            HStack(spacing: 5) {
                Button { deck.togglePlay() } label: {
                    Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(deck.isPlaying ? accent : bgPanel)
                        .foregroundColor(deck.isPlaying ? .black : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.7), lineWidth: 1))
                }
                Button { deck.pressMainCue() } label: {
                    Text("CUE")
                        .font(.system(size: 11, weight: .black))
                        .frame(width: 44, height: 34)
                        .background(bgPanel)
                        .foregroundColor(amber)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(amber.opacity(0.6), lineWidth: 0.9))
                }
                Button { deck.syncTempo(toTargetBPM: otherDeck.effectiveBPM) } label: {
                    Text("SYNC")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 42, height: 34)
                        .background(emerald.opacity(0.18))
                        .foregroundColor(emerald)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Button { deck.tapBPM() } label: {
                    Text("TAP")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 34, height: 34)
                        .background(bgPanel)
                        .foregroundColor(amber)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Button { deck.nudge(by: -1.5) } label: {
                    Text("◄")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 24, height: 34)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                Button { deck.nudge(by: 1.5) } label: {
                    Text("►")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 24, height: 34)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
        }
        .padding(7)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(deck.isPlaying ? accent.opacity(0.65) : border, lineWidth: deck.isPlaying ? 1.2 : 0.8)
        )
    }

    private func verticalPitchRail(deck: KongMixDeck, accent: Color) -> some View {
        let pct = Int(((deck.tempoRate - 1.0) * 100.0).rounded())
        return VStack(spacing: 4) {
            Text(pct == 0 ? "0%" : (pct > 0 ? "+\(pct)%" : "\(pct)%"))
                .font(.system(size: 9, weight: .black))
                .monospacedDigit()
                .foregroundColor(accent)

            // Rotated vertical pitch slider
            GeometryReader { g in
                Slider(
                    value: Binding(get: { deck.tempoRate }, set: { deck.setTempoRate($0) }),
                    in: 0.75...1.25
                )
                .tint(accent)
                .frame(width: max(60, g.size.height))
                .rotationEffect(.degrees(-90))
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            .frame(width: 30)

            Button { deck.setTempoRate(1.0) } label: {
                Text("0")
                    .font(.system(size: 9, weight: .black))
                    .frame(width: 26, height: 18)
                    .background(bgPanel)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Button { deck.toggleKeyLock() } label: {
                Text("KEY")
                    .font(.system(size: 8, weight: .black))
                    .frame(width: 26, height: 18)
                    .background(deck.keyLock ? emerald.opacity(0.24) : bgPanel)
                    .foregroundColor(deck.keyLock ? emerald : textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .frame(width: 34)
    }

    // CENTER HARDWARE MIXER (Landscape)
    private var landscapeCenterMixer: some View {
        VStack(spacing: 5) {
            // Dual 3-Band EQ + Color Filter + Center Stereo VU
            HStack(spacing: 5) {
                compactEQStack(deck: mixer.deckA, accent: cyanA)

                // Stereo LED VU Meter Bridge
                VStack(spacing: 3) {
                    HStack(spacing: 3) {
                        verticalLEDMeter(level: mixer.deckA.vuLevel)
                        verticalLEDMeter(level: mixer.deckB.vuLevel)
                    }
                    .frame(maxHeight: .infinity)
                    HStack(spacing: 6) {
                        Text("A").font(.system(size: 8.5, weight: .black)).foregroundColor(cyanA)
                        Text("B").font(.system(size: 8.5, weight: .black)).foregroundColor(crimsonB)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
                .background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                compactEQStack(deck: mixer.deckB, accent: crimsonB)
            }
            .frame(maxHeight: .infinity)

            // Dual Channel Gain Sliders
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Text("A").font(.system(size: 9, weight: .black)).foregroundColor(cyanA)
                    Slider(value: Binding(get: { mixer.deckA.deckGain }, set: { mixer.deckA.setDeckGain($0) }), in: 0...1)
                        .tint(cyanA)
                }
                HStack(spacing: 3) {
                    Slider(value: Binding(get: { mixer.deckB.deckGain }, set: { mixer.deckB.setDeckGain($0) }), in: 0...1)
                        .tint(crimsonB)
                    Text("B").font(.system(size: 9, weight: .black)).foregroundColor(crimsonB)
                }
            }

            // Hardware Crossfader + Automix Row
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Button { mixer.setCrossfader(-1.0) } label: {
                        Text("A")
                            .font(.system(size: 10, weight: .black))
                            .frame(width: 22, height: 22)
                            .background(mixer.crossfader <= -0.9 ? cyanA : cyanA.opacity(0.18))
                            .foregroundColor(mixer.crossfader <= -0.9 ? .black : cyanA)
                            .clipShape(Circle())
                    }
                    Slider(value: Binding(get: { mixer.crossfader }, set: { mixer.setCrossfader($0) }), in: -1...1)
                        .tint(mixer.crossfader < -0.15 ? cyanA : (mixer.crossfader > 0.15 ? crimsonB : .white))
                    Button { mixer.setCrossfader(1.0) } label: {
                        Text("B")
                            .font(.system(size: 10, weight: .black))
                            .frame(width: 22, height: 22)
                            .background(mixer.crossfader >= 0.9 ? crimsonB : crimsonB.opacity(0.18))
                            .foregroundColor(mixer.crossfader >= 0.9 ? .black : crimsonB)
                            .clipShape(Circle())
                    }
                }

                HStack(spacing: 4) {
                    Button { mixer.setCrossfader(0) } label: {
                        Text("50/50")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(abs(mixer.crossfader) < 0.08 ? Color.white : bgPanel)
                            .foregroundColor(abs(mixer.crossfader) < 0.08 ? .black : .white)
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
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(bgPanel)
                            .foregroundColor(textMuted)
                            .clipShape(Capsule())
                    }

                    Button { mixer.startAutoCrossfade() } label: {
                        Text(mixer.isAutoMixing ? "STOP" : "AUTO")
                            .font(.system(size: 9.5, weight: .black))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(mixer.isAutoMixing ? amber : amber.opacity(0.22))
                            .foregroundColor(mixer.isAutoMixing ? .black : amber)
                            .clipShape(Capsule())
                    }

                    Button { mixer.pauseBoth() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9.5))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(bgPanel)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(6)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(7)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.9))
    }

    private func compactEQStack(deck: KongMixDeck, accent: Color) -> some View {
        VStack(spacing: 3) {
            miniEQBand(label: "HI", db: deck.eqHighDb, color: emerald,
                       set: { deck.setEQHigh($0) }, kill: { deck.setEQHigh(deck.eqHighDb <= -15 ? 0 : -18) })
            miniEQBand(label: "MID", db: deck.eqMidDb, color: amber,
                       set: { deck.setEQMid($0) }, kill: { deck.setEQMid(deck.eqMidDb <= -15 ? 0 : -18) })
            miniEQBand(label: "LOW", db: deck.eqLowDb, color: accent,
                       set: { deck.setEQLow($0) }, kill: { deck.setEQLow(deck.eqLowDb <= -15 ? 0 : -18) })
            // Color Filter Sweep
            VStack(spacing: 0) {
                HStack {
                    Button { deck.setFilterSweep(0) } label: {
                        Text(deck.filterSweep < -0.05 ? "LPF" : (deck.filterSweep > 0.05 ? "HPF" : "FLT"))
                            .font(.system(size: 8, weight: .black))
                            .foregroundColor(abs(deck.filterSweep) > 0.05 ? amber : textMuted)
                    }
                    Spacer()
                    Button("RST") { deck.resetEQAndFilter() }
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundColor(textMuted)
                }
                Slider(value: Binding(get: { deck.filterSweep }, set: { deck.setFilterSweep($0) }), in: -1...1)
                    .tint(amber)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func miniEQBand(label: String, db: Double, color: Color, set: @escaping (Double) -> Void, kill: @escaping () -> Void) -> some View {
        let killed = db <= -15
        return VStack(spacing: 0) {
            HStack {
                Button(action: kill) {
                    Text(killed ? "KILL" : label)
                        .font(.system(size: 8, weight: .black))
                        .foregroundColor(killed ? .red : color)
                }
                Spacer()
                let r = Int(db.rounded())
                Text(r > 0 ? "+\(r)" : "\(r)")
                    .font(.system(size: 8, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(r == 0 ? textMuted : color)
            }
            Slider(value: Binding(get: { db }, set: { set($0) }), in: -18...12)
                .tint(color)
        }
    }

    // =========================================================================
    // MARK: - PORTRAIT DJAY CONSOLE (When Held Vertically)
    // =========================================================================

    private var portraitDjayConsole: some View {
        VStack(spacing: 0) {
            // Top Brand + Login + Mode Row
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "dial.high.fill").foregroundColor(cyanA)
                    Text("Kong MIX")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                }
                Spacer()
                Text("หมุนแนวนอน = Pro View")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(textMuted)
                accountButton
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(bgDeck)

            // Dual Track Headers + Parallel Waveforms
            HStack(spacing: 6) {
                compactTrackPill(deck: mixer.deckA, accent: cyanA) { pickerDeck = .a }
                compactTrackPill(deck: mixer.deckB, accent: crimsonB) { pickerDeck = .b }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
            .background(bgDeck)

            VStack(spacing: 2) {
                MixWaveformRow(deck: mixer.deckA, accent: cyanA, hotCueColors: [cyanA, emerald, amber, purple])
                MixWaveformRow(deck: mixer.deckB, accent: crimsonB, hotCueColors: [crimsonB, emerald, amber, purple])
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .background(bgDeck)

            // Portrait Mode Bar
            HStack(spacing: 4) {
                ForEach(MixOverlayMode.allCases) { m in
                    let active = (!portraitShowEQ && overlayMode == m)
                    Button {
                        portraitShowEQ = false
                        overlayMode = m
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? Color.white : bgPanel)
                            .foregroundColor(active ? .black : textMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
                Button { portraitShowEQ.toggle() } label: {
                    Text("EQ")
                        .font(.system(size: 10, weight: .black))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(portraitShowEQ ? amber : bgPanel)
                        .foregroundColor(portraitShowEQ ? .black : amber)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    if portraitShowEQ {
                        HStack(alignment: .top, spacing: 8) {
                            compactEQStack(deck: mixer.deckA, accent: cyanA)
                                .padding(8).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                            HStack(spacing: 3) {
                                verticalLEDMeter(level: mixer.deckA.vuLevel)
                                verticalLEDMeter(level: mixer.deckB.vuLevel)
                            }
                            .frame(height: 170)
                            .padding(6).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                            compactEQStack(deck: mixer.deckB, accent: crimsonB)
                                .padding(8).background(bgDeck).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    } else if overlayMode == .decks {
                        HStack(spacing: 8) {
                            landscapeDeckColumn(deck: mixer.deckA, otherDeck: mixer.deckB, accent: cyanA, platterSize: 128) { pickerDeck = .a }
                            landscapeDeckColumn(deck: mixer.deckB, otherDeck: mixer.deckA, accent: crimsonB, platterSize: 128) { pickerDeck = .b }
                        }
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
                            .frame(height: 180)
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

            // Pinned Bottom Crossfader Dock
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
                    Slider(value: Binding(get: { mixer.crossfader }, set: { mixer.setCrossfader($0) }), in: -1...1)
                        .tint(mixer.crossfader < -0.15 ? cyanA : (mixer.crossfader > 0.15 ? crimsonB : .white))
                    Button { mixer.setCrossfader(1) } label: {
                        Text("B")
                            .font(.system(size: 11, weight: .black))
                            .frame(width: 26, height: 26)
                            .background(mixer.crossfader >= 0.9 ? crimsonB : crimsonB.opacity(0.2))
                            .foregroundColor(mixer.crossfader >= 0.9 ? .black : crimsonB)
                            .clipShape(Circle())
                    }
                }
                HStack(spacing: 6) {
                    Button("50 / 50") { mixer.setCrossfader(0) }
                        .font(.system(size: 10.5, weight: .bold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(abs(mixer.crossfader) < 0.08 ? Color.white : bgPanel)
                        .foregroundColor(abs(mixer.crossfader) < 0.08 ? .black : .white)
                        .clipShape(Capsule())
                    Menu {
                        ForEach(MixAutomixStyle.allCases) { st in
                            Button(st.rawValue) { mixer.automixStyle = st }
                        }
                    } label: {
                        Text(mixer.automixStyle.rawValue)
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(bgPanel).foregroundColor(textMuted).clipShape(Capsule())
                    }
                    Button { mixer.startAutoCrossfade() } label: {
                        Text(mixer.isAutoMixing ? "กำลัง Automix..." : "Automix 5วิ")
                            .font(.system(size: 10.5, weight: .black))
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(mixer.isAutoMixing ? amber : amber.opacity(0.22))
                            .foregroundColor(mixer.isAutoMixing ? .black : amber)
                            .clipShape(Capsule())
                    }
                    Button { mixer.pauseBoth() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(bgPanel).foregroundColor(.white).clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(bgDeck)
            .overlay(alignment: .top) { Rectangle().fill(border).frame(height: 0.8) }
        }
    }

    // =========================================================================
    // MARK: - Shared Performance Sub-Panels (Hot Cues / Loops / XY FX / Sampler)
    // =========================================================================

    private func deckPerformancePadsPanel(deck: KongMixDeck, accent: Color) -> some View {
        let cueCols: [Color] = [cyanA, emerald, amber, purple]
        let beatsList: [(String, Double)] = [("1/2", 0.5), ("1B", 1), ("4B", 4), ("8B", 8)]
        return VStack(spacing: 6) {
            HStack {
                Text("HOT CUES • \(deck.deckId.rawValue)")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundColor(accent)
                Spacer()
                if deck.loopActive {
                    Button("EXIT LOOP") { deck.clearLoop() }
                        .font(.system(size: 9, weight: .black))
                        .foregroundColor(crimsonB)
                }
            }
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { i in
                    let saved = deck.hotCues[i]
                    let col = cueCols[i]
                    Button { deck.triggerHotCue(index: i) } label: {
                        VStack(spacing: 2) {
                            Text("C\(i + 1)").font(.system(size: 11, weight: .black))
                            Text(saved != nil ? formatTime(saved!) : "SET")
                                .font(.system(size: 8.5, weight: .semibold)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 8)
                        .background(saved != nil ? col.opacity(0.28) : bgPanel)
                        .foregroundColor(saved != nil ? col : textMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(saved != nil ? col : border, lineWidth: 1))
                    }
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in deck.clearHotCue(index: i) })
                }
            }

            HStack(spacing: 5) {
                ForEach(beatsList, id: \.0) { label, b in
                    let active = deck.loopActive && abs(deck.loopBeats - b) < 0.05
                    Button { deck.toggleBeatLoop(beats: b) } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "repeat").font(.system(size: 10, weight: .bold))
                            Text(label).font(.system(size: 10, weight: .black))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 8)
                        .background(active ? amber : bgPanel)
                        .foregroundColor(active ? .black : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? amber : border, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func deckXYFXPanel(deck: KongMixDeck, accent: Color) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text("XY ECHO FX • DECK \(deck.deckId.rawValue)")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundColor(accent)
                Spacer()
                Button {
                    fxHold.toggle()
                    if !fxHold { deck.setXYFX(enabled: false, x: deck.fxX, y: 0) }
                } label: {
                    Text("HOLD")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(fxHold ? amber : bgPanel)
                        .foregroundColor(fxHold ? .black : textMuted)
                        .clipShape(Capsule())
                }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: [bgPanel, accent.opacity(deck.fxEnabled ? 0.28 : 0.08)], startPoint: .bottomLeading, endPoint: .topTrailing))
                    if deck.fxEnabled {
                        let px = CGFloat(deck.fxX) * geo.size.width
                        let py = CGFloat(1.0 - deck.fxY) * geo.size.height
                        Circle().fill(accent.opacity(0.35)).frame(width: 44, height: 44).position(x: px, y: py)
                        Circle().fill(accent).frame(width: 16, height: 16).overlay(Circle().stroke(.white, lineWidth: 2)).position(x: px, y: py)
                    } else {
                        Text("แตะลากใส่ Echo / Delay")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(textMuted)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(deck.fxEnabled ? accent : border, lineWidth: 1))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let nx = max(0, min(1, Double(val.location.x / max(1, geo.size.width))))
                            let ny = max(0, min(1, Double(1.0 - val.location.y / max(1, geo.size.height))))
                            deck.setXYFX(enabled: true, x: nx, y: ny)
                        }
                        .onEnded { _ in
                            if !fxHold { deck.setXYFX(enabled: false, x: deck.fxX, y: 0) }
                        }
                )
            }
        }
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
                        Text(pad.rawValue).font(.system(size: 10.5, weight: .black)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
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
                    .frame(width: 8)
            }
        }
    }

    private var accountButton: some View {
        Button {
            if auth.isSignedIn {
                showSignOutConfirm = true
            } else {
                auth.showLoginSheet = true
            }
        } label: {
            if auth.isSignedIn {
                Image(systemName: "person.crop.circle.fill.badge.checkmark")
                    .font(.system(size: 18))
                    .foregroundColor(emerald)
            } else {
                HStack(spacing: 3) {
                    Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 11))
                    Text("Login").font(.system(size: 10.5, weight: .bold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(bgPanel)
                .foregroundColor(.white)
                .clipShape(Capsule())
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
    let deckId: MixDeckID
    var id: String { deckId.rawValue }
}

// MARK: - Interactive Vinyl Platter with Tonearm & Scratching

private struct MixVinylPlatter: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let size: CGFloat
    let onEmptyTap: () -> Void

    @State private var angle: Double = 0
    @State private var lastDragY: CGFloat? = nil

    var body: some View {
        let progress = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0
        let recordSize = size * 0.90
        let labelSize = size * 0.39

        return ZStack {
            Circle()
                .fill(Color(white: 0.11))
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 2))

            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: size - 4, height: size - 4)

            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(white: 0.17), Color(white: 0.05), Color(white: 0.14), Color(white: 0.04)],
                        center: .center,
                        startRadius: labelSize * 0.4,
                        endRadius: recordSize * 0.5
                    ))
                    .frame(width: recordSize, height: recordSize)

                Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: recordSize * 0.85, height: recordSize * 0.85)
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 0.7).frame(width: recordSize * 0.70, height: recordSize * 0.70)
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: recordSize * 0.56, height: recordSize * 0.56)

                RoundedRectangle(cornerRadius: 1.5)
                    .fill(accent)
                    .frame(width: 3.5, height: recordSize * 0.16)
                    .offset(y: -recordSize * 0.36)

                if let art = deck.track?.thumbnailUrl, let url = URL(string: art), !art.isEmpty {
                    AsyncImage(url: url) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Circle().fill(Color(white: 0.15))
                        }
                    }
                    .frame(width: labelSize, height: labelSize)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(accent.opacity(0.85), lineWidth: 1.5))
                } else {
                    Circle()
                        .fill(Color(white: 0.15))
                        .frame(width: labelSize, height: labelSize)
                        .overlay(
                            VStack(spacing: 1) {
                                Text("DECK \(deck.deckId.rawValue)")
                                    .font(.system(size: 10, weight: .black))
                                    .foregroundColor(accent)
                                Text("แตะโหลด")
                                    .font(.system(size: 8.5))
                                    .foregroundColor(.gray)
                            }
                        )
                }

                Circle()
                    .fill(Color.black)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1))
            }
            .rotationEffect(.degrees(angle))
            .onChange(of: deck.currentTime) { _ in
                if deck.isPlaying && lastDragY == nil {
                    withAnimation(.linear(duration: 0.12)) { angle += 14 * deck.tempoRate }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { val in
                        guard deck.track != nil else { return }
                        if let prev = lastDragY {
                            let dy = val.location.y - prev
                            angle += Double(dy) * 1.4
                            deck.scratch(byDeltaSeconds: Double(dy) * 0.045)
                        }
                        lastDragY = val.location.y
                    }
                    .onEnded { _ in lastDragY = nil }
            )
            .onTapGesture {
                if deck.track == nil { onEmptyTap() } else { deck.togglePlay() }
            }

            // Tonearm
            VStack(spacing: 0) {
                Circle().fill(Color(white: 0.48)).frame(width: 11, height: 11).overlay(Circle().stroke(.black, lineWidth: 1.5))
                Rectangle().fill(Color(white: 0.68)).frame(width: 2.5, height: size * 0.40)
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 6, height: 10)
            }
            .rotationEffect(.degrees(deck.isPlaying ? 22 : 4), anchor: .top)
            .offset(x: size * 0.43, y: -size * 0.10)
            .animation(.easeInOut(duration: 0.3), value: deck.isPlaying)
            .allowsHitTesting(false)

            if deck.isLoading {
                ProgressView().tint(.white).padding(10).background(Color.black.opacity(0.65)).clipShape(Circle())
            }
        }
    }
}

// MARK: - Stacked Parallel Waveform Row

private struct MixWaveformRow: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let hotCueColors: [Color]

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let progress = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0
            let bars = deck.waveformBars

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75))

                if deck.loopActive && deck.duration > 0 {
                    let sx = CGFloat(deck.loopStartSec / deck.duration) * w
                    let ex = CGFloat(deck.loopEndSec / deck.duration) * w
                    Rectangle().fill(Color.yellow.opacity(0.28)).frame(width: max(4, ex - sx), height: h).offset(x: sx)
                }

                HStack(alignment: .center, spacing: 1) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, amp in
                        let passed = (Double(idx) / Double(max(1, bars.count))) <= progress
                        RoundedRectangle(cornerRadius: 1)
                            .fill(passed ? accent : accent.opacity(0.3))
                            .frame(height: max(3, CGFloat(amp) * (h - 4)))
                    }
                }
                .padding(.horizontal, 2)

                if deck.duration > 0 {
                    ForEach(0..<deck.hotCues.count, id: \.self) { i in
                        if let cue = deck.hotCues[i] {
                            let cx = CGFloat(max(0, min(1, cue / deck.duration))) * w
                            Rectangle().fill(hotCueColors[i % hotCueColors.count]).frame(width: 2, height: h).offset(x: cx)
                        }
                    }
                }

                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: h)
                    .shadow(color: accent, radius: 3)
                    .offset(x: CGFloat(progress) * (w - 2))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard deck.duration > 0 else { return }
                        let ratio = max(0, min(1, Double(val.location.x / w)))
                        deck.seek(to: ratio * deck.duration)
                    }
            )
        }
        .frame(height: 22)
    }
}

// MARK: - Track Picker Sheet (YouTube Search + Personalized Feed + History + Liked + Local Favorites)

private struct KongMixTrackPickerSheet: View {
    let deckId: MixDeckID
    @ObservedObject var library: MixLibraryStore
    @ObservedObject var auth: KongMixAuthService
    let onSelect: (MixTrack) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var results: [MixTrack] = []
    @State private var isLoading = false
    @State private var tab = 0 // 0 = ค้นหา/แนะนำ, 1 = ประวัติ YouTube, 2 = ที่ถูกใจ, 3 = เพลงล่าสุดในเครื่อง

    private let bgDark = Color(red: 11/255, green: 12/255, blue: 16/255)
    private let bgCard = Color(red: 22/255, green: 24/255, blue: 31/255)
    private let bgChip = Color(red: 36/255, green: 39/255, blue: 48/255)
    private let accent: Color
    private let textMuted = Color(red: 155/255, green: 160/255, blue: 172/255)

    init(deckId: MixDeckID, library: MixLibraryStore, auth: KongMixAuthService, onSelect: @escaping (MixTrack) -> Void) {
        self.deckId = deckId
        self.library = library
        self.auth = auth
        self.onSelect = onSelect
        self.accent = deckId == .a
            ? Color(red: 0/255, green: 212/255, blue: 255/255)
            : Color(red: 255/255, green: 45/255, blue: 85/255)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("โหลดเพลงเข้า DECK \(deckId.rawValue)")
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
                    tabBtn("ล่าสุดในแอป", idx: 3)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    if tab == 3 {
                        let list = library.recentTracks
                        if list.isEmpty {
                            Text("ยังไม่มีประวัติการโหลดเพลงใน Kong MIX")
                                .font(.system(size: 13))
                                .foregroundColor(textMuted)
                                .padding(.vertical, 40)
                        } else {
                            ForEach(list) { row($0) }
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
            if idx != 3 { loadTab(idx) }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(tab == idx ? accent.opacity(0.24) : bgChip)
                .foregroundColor(tab == idx ? accent : .white)
                .clipShape(Capsule())
        }
    }

    private func row(_ item: MixTrack) -> some View {
        Button {
            onSelect(item)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(bgChip)
                    }
                }
                .frame(width: 84, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(item.channel.isEmpty ? "YouTube" : item.channel)
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                        .lineLimit(1)
                }
                Spacer()
                Text("โหลด")
                    .font(.system(size: 11, weight: .heavy))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(accent.opacity(0.2))
                    .foregroundColor(accent)
                    .clipShape(Capsule())
            }
            .padding(8)
            .background(bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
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
                onSelect(MixTrack(id: vid, title: "YouTube Track", channel: "YouTube"))
                dismiss()
                return
            }
            results = (try? await KongMixSearchService.search(query: q)) ?? []
            isLoading = false
        }
    }
}
