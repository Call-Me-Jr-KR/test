import SwiftUI

private enum DJConsoleMode: String, CaseIterable, Identifiable {
    case turntables = "Turntables"
    case mixer = "EQ / Filter"
    case fxPads = "FX / Pads"
    case sampler = "Sampler"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .turntables: return "opticaldisc.fill"
        case .mixer: return "slider.vertical.3"
        case .fxPads: return "square.grid.2x2.fill"
        case .sampler: return "waveform.badge.plus"
        }
    }
}

struct DJMixerView: View {
    @ObservedObject var mixer: DJMixerController
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var auth: YouTubeAuthService

    @State private var mode: DJConsoleMode = .turntables
    @State private var pickerTargetDeck: DJDeckID? = nil
    @State private var fxTargetDeck: DJDeckID = .a
    @State private var fxHold: Bool = false

    private let bgDark = Color(red: 10/255, green: 11/255, blue: 14/255)
    private let bgDeck = Color(red: 19/255, green: 20/255, blue: 26/255)
    private let bgPanel = Color(red: 26/255, green: 28/255, blue: 36/255)
    private let border = Color(red: 46/255, green: 49/255, blue: 62/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let crimsonB = Color(red: 255/255, green: 45/255, blue: 85/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let purple = Color(red: 168/255, green: 85/255, blue: 247/255)
    private let textMuted = Color(red: 154/255, green: 158/255, blue: 172/255)

    var body: some View {
        VStack(spacing: 0) {
            // 1. Iconic djay Top Bar + Dual Stacked Parallel Waveforms
            topDeckStrip
            parallelWaveformRack

            // 2. djay Mode Switcher Bar (Turntables | EQ/Filter | FX/Pads | Sampler)
            modeSwitcherBar

            // 3. Active Mode Workspace (scrollable)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    switch mode {
                    case .turntables:
                        dualTurntablesWorkspace
                    case .mixer:
                        djayMixerEQWorkspace
                    case .fxPads:
                        djayFXAndPadsWorkspace
                    case .sampler:
                        djaySamplerWorkspace
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }

            // 4. Always-Pinned djay Bottom Crossfader & Automix Dock
            pinnedCrossfaderDock
        }
        .background(bgDark)
        .sheet(item: Binding(
            get: { pickerTargetDeck.map { DJDeckSheetItem(deckId: $0) } },
            set: { pickerTargetDeck = $0?.deckId }
        )) { item in
            DJTrackPickerSheet(
                deckId: item.deckId,
                library: library,
                auth: auth,
                onSelect: { track in
                    if item.deckId == .a {
                        mixer.deckA.loadTrack(track, autoPlay: false)
                    } else {
                        mixer.deckB.loadTrack(track, autoPlay: false)
                    }
                    player.showToast("โหลดเข้า Deck \(item.deckId.rawValue): \(track.title.prefix(24))")
                }
            )
        }
    }

    // MARK: - 1. Top Dual-Deck Header Strip (djay Style)

    private var topDeckStrip: some View {
        HStack(spacing: 6) {
            deckMiniHeader(deck: mixer.deckA, accent: cyanA, isLeft: true) {
                pickerTargetDeck = .a
            }
            deckMiniHeader(deck: mixer.deckB, accent: crimsonB, isLeft: false) {
                pickerTargetDeck = .b
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 5)
        .background(bgDeck)
    }

    private func deckMiniHeader(deck: DJDeckEngine, accent: Color, isLeft: Bool, onPick: @escaping () -> Void) -> some View {
        Button(action: onPick) {
            HStack(spacing: 6) {
                Text(deck.deckId.rawValue)
                    .font(.system(size: 11, weight: .black))
                    .frame(width: 22, height: 22)
                    .background(accent)
                    .foregroundColor(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                VStack(alignment: .leading, spacing: 1) {
                    Text(deck.track?.title ?? "แตะเลือกเพลง...")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(deck.track == nil ? textMuted : .white)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(String(format: "%.1f BPM", deck.effectiveBPM))
                            .font(.system(size: 9.5, weight: .heavy))
                            .monospacedDigit()
                            .foregroundColor(accent)
                        if deck.duration > 0 {
                            Text("-\(formatTime(max(0, deck.duration - deck.currentTime)))")
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundColor(textMuted)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "music.note.list")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(accent.opacity(0.85))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(bgPanel)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(deck.isPlaying ? accent.opacity(0.75) : border, lineWidth: 1)
            )
        }
    }

    // MARK: - Parallel Stacked Frequency Waveforms (Deck A over Deck B)

    private var parallelWaveformRack: some View {
        VStack(spacing: 2) {
            DJParallelWaveformRow(deck: mixer.deckA, accent: cyanA, hotCueColors: [cyanA, emerald, amber, purple])
            DJParallelWaveformRow(deck: mixer.deckB, accent: crimsonB, hotCueColors: [crimsonB, emerald, amber, purple])
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .background(bgDeck)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - 2. djay Mode Switcher Bar

    private var modeSwitcherBar: some View {
        HStack(spacing: 5) {
            ForEach(DJConsoleMode.allCases) { m in
                let active = (mode == m)
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { mode = m }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: m.icon).font(.system(size: 10.5, weight: .bold))
                        Text(m.rawValue).font(.system(size: 10.5, weight: .bold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(active ? Color.white : bgPanel)
                    .foregroundColor(active ? .black : textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }

            if let cur = player.currentTrack, !cur.isPlaylist, mixer.deckA.track == nil {
                Button {
                    player.pause()
                    mixer.deckA.loadTrack(cur, autoPlay: false)
                    player.showToast("โหลดเพลงที่ฟังอยู่เข้า Deck A แล้ว")
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(cyanA)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(cyanA.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(bgDark)
    }

    // MARK: - MODE 1: Classic djay Dual Vinyl Turntables (Side-by-Side!)

    private var dualTurntablesWorkspace: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                DJTurntableDeckView(
                    deck: mixer.deckA,
                    otherDeck: mixer.deckB,
                    accent: cyanA,
                    onPickTrack: { pickerTargetDeck = .a }
                )
                DJTurntableDeckView(
                    deck: mixer.deckB,
                    otherDeck: mixer.deckA,
                    accent: crimsonB,
                    onPickTrack: { pickerTargetDeck = .b }
                )
            }

            // Quick Tempo / Pitch Strip for both decks
            HStack(spacing: 8) {
                tempoMiniStrip(deck: mixer.deckA, accent: cyanA)
                tempoMiniStrip(deck: mixer.deckB, accent: crimsonB)
            }

            // Quick Color Filter Sweep Bar right under turntables (classic djay quick filter!)
            HStack(spacing: 8) {
                quickFilterPill(deck: mixer.deckA, accent: cyanA)
                quickFilterPill(deck: mixer.deckB, accent: crimsonB)
            }
        }
    }

    private func tempoMiniStrip(deck: DJDeckEngine, accent: Color) -> some View {
        let pct = Int(((deck.tempoRate - 1.0) * 100.0).rounded())
        return VStack(spacing: 4) {
            HStack {
                Text("TEMPO \(deck.deckId.rawValue)")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundColor(textMuted)
                Spacer()
                Text(pct == 0 ? "0%" : (pct > 0 ? "+\(pct)%" : "\(pct)%"))
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(accent)
                Button { deck.setTempoRate(1.0) } label: {
                    Text("0")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Button { deck.toggleKeyLock() } label: {
                    Text("KEY")
                        .font(.system(size: 8.5, weight: .black))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(deck.keyLock ? emerald.opacity(0.24) : bgPanel)
                        .foregroundColor(deck.keyLock ? emerald : textMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            Slider(
                value: Binding(get: { deck.tempoRate }, set: { deck.setTempoRate($0) }),
                in: 0.75...1.25
            )
            .tint(accent)
        }
        .padding(8)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: 0.7))
    }

    private func quickFilterPill(deck: DJDeckEngine, accent: Color) -> some View {
        let label: String = {
            if deck.filterSweep < -0.05 { return "LPF \(Int(abs(deck.filterSweep) * 100))%" }
            if deck.filterSweep > 0.05 { return "HPF \(Int(deck.filterSweep * 100))%" }
            return "FILTER OFF"
        }()
        return VStack(spacing: 3) {
            HStack {
                Text("LPF")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(deck.filterSweep < -0.05 ? cyanA : textMuted)
                Spacer()
                Button { deck.setFilterSweep(0) } label: {
                    Text(label)
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundColor(abs(deck.filterSweep) > 0.05 ? amber : textMuted)
                }
                Spacer()
                Text("HPF")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(deck.filterSweep > 0.05 ? crimsonB : textMuted)
            }
            Slider(
                value: Binding(get: { deck.filterSweep }, set: { deck.setFilterSweep($0) }),
                in: -1.0...1.0
            )
            .tint(abs(deck.filterSweep) > 0.05 ? amber : accent)
        }
        .padding(8)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(abs(deck.filterSweep) > 0.05 ? amber.opacity(0.6) : border, lineWidth: 0.8))
    }

    // MARK: - MODE 2: djay Pro Mixer (Dual 3-Band EQ + Color Filter + Stereo VU Meters + Channel Faders)

    private var djayMixerEQWorkspace: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                // Deck A EQ + Filter Column
                djayEQColumn(deck: mixer.deckA, accent: cyanA)

                // Center Stereo LED VU Meter Bridge
                VStack(spacing: 6) {
                    Text("VU")
                        .font(.system(size: 9.5, weight: .black))
                        .foregroundColor(textMuted)
                    HStack(spacing: 4) {
                        verticalVUMeter(level: mixer.deckA.vuLevel, accent: cyanA)
                        verticalVUMeter(level: mixer.deckB.vuLevel, accent: crimsonB)
                    }
                    .frame(height: 190)
                    HStack(spacing: 8) {
                        Text("A").font(.system(size: 9.5, weight: .black)).foregroundColor(cyanA)
                        Text("B").font(.system(size: 9.5, weight: .black)).foregroundColor(crimsonB)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 7)
                .background(bgDeck)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.7))

                // Deck B EQ + Filter Column
                djayEQColumn(deck: mixer.deckB, accent: crimsonB)
            }

            // Channel Gain Faders + Reset Bar
            HStack(spacing: 8) {
                channelVolCard(deck: mixer.deckA, accent: cyanA)
                channelVolCard(deck: mixer.deckB, accent: crimsonB)
            }
        }
    }

    private func djayEQColumn(deck: DJDeckEngine, accent: Color) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("EQ \(deck.deckId.rawValue)")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(accent)
                Spacer()
                Button("RESET") { deck.resetEQAndFilter() }
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(bgPanel)
                    .foregroundColor(textMuted)
                    .clipShape(Capsule())
            }

            eqBandControl(title: "HIGH", db: deck.eqHighDb, color: emerald,
                          onChange: { deck.setEQHigh($0) },
                          onKill: { deck.setEQHigh(deck.eqHighDb <= -15 ? 0 : -18) })
            eqBandControl(title: "MID", db: deck.eqMidDb, color: amber,
                          onChange: { deck.setEQMid($0) },
                          onKill: { deck.setEQMid(deck.eqMidDb <= -15 ? 0 : -18) })
            eqBandControl(title: "LOW", db: deck.eqLowDb, color: accent,
                          onChange: { deck.setEQLow($0) },
                          onKill: { deck.setEQLow(deck.eqLowDb <= -15 ? 0 : -18) })

            // djay Filter Sweep Knob/Slider
            VStack(spacing: 2) {
                HStack {
                    Button { deck.setFilterSweep(0) } label: {
                        Text("FILTER")
                            .font(.system(size: 9, weight: .black))
                            .foregroundColor(abs(deck.filterSweep) > 0.05 ? amber : textMuted)
                    }
                    Spacer()
                    Text(deck.filterSweep < -0.05 ? "LPF" : (deck.filterSweep > 0.05 ? "HPF" : "OFF"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(abs(deck.filterSweep) > 0.05 ? amber : textMuted)
                }
                Slider(value: Binding(get: { deck.filterSweep }, set: { deck.setFilterSweep($0) }), in: -1...1)
                    .tint(amber)
            }
        }
        .padding(9)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.7))
    }

    private func eqBandControl(
        title: String,
        db: Double,
        color: Color,
        onChange: @escaping (Double) -> Void,
        onKill: @escaping () -> Void
    ) -> some View {
        let killed = db <= -15
        let rounded = Int(db.rounded())
        return VStack(spacing: 2) {
            HStack {
                Button(action: onKill) {
                    Text(killed ? "KILL" : title)
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(killed ? Color.red.opacity(0.32) : bgPanel)
                        .foregroundColor(killed ? Color.red : color)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Spacer()
                Text(rounded > 0 ? "+\(rounded)dB" : "\(rounded)dB")
                    .font(.system(size: 9.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(rounded == 0 ? textMuted : color)
            }
            Slider(value: Binding(get: { db }, set: { onChange($0) }), in: -18...12)
                .tint(color)
        }
    }

    private func verticalVUMeter(level: Double, accent: Color) -> some View {
        VStack(spacing: 2.5) {
            ForEach((0..<16).reversed(), id: \.self) { idx in
                let threshold = Double(idx + 1) / 16.0
                let lit = level >= threshold
                let col: Color = idx >= 13 ? Color.red : (idx >= 10 ? amber : emerald)
                RoundedRectangle(cornerRadius: 2)
                    .fill(lit ? col : Color.white.opacity(0.08))
                    .frame(width: 10)
            }
        }
    }

    private func channelVolCard(deck: DJDeckEngine, accent: Color) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text("CH \(deck.deckId.rawValue) VOL")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(accent)
                Spacer()
                Text("\(Int((deck.deckGain * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
            }
            Slider(value: Binding(get: { deck.deckGain }, set: { deck.setDeckGain($0) }), in: 0...1)
                .tint(accent)
        }
        .padding(9)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: 0.7))
    }

    // MARK: - MODE 3: djay XY FX Touch Pad + Hot Cue & Beat-Loop Performance Pads

    private var djayFXAndPadsWorkspace: some View {
        let targetDeck = fxTargetDeck == .a ? mixer.deckA : mixer.deckB
        let accent = fxTargetDeck == .a ? cyanA : crimsonB

        return VStack(spacing: 10) {
            // Deck Selector + HOLD
            HStack(spacing: 8) {
                fxDeckTab("DECK A FX", id: .a, color: cyanA)
                fxDeckTab("DECK B FX", id: .b, color: crimsonB)
                Button {
                    fxHold.toggle()
                    if !fxHold { targetDeck.setXYFX(enabled: false, x: targetDeck.fxX, y: 0) }
                } label: {
                    Text("HOLD")
                        .font(.system(size: 11, weight: .black))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(fxHold ? amber : bgPanel)
                        .foregroundColor(fxHold ? .black : textMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            // Glowing 2D XY Echo/Delay FX Touch Pad (Classic djay Touch FX!)
            VStack(spacing: 6) {
                HStack {
                    Text("TOUCH FX PAD • ECHO / DELAY")
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(accent)
                    Spacer()
                    Text(targetDeck.fxEnabled ? "WET \(Int(targetDeck.fxY * 100))% • \(Int(80 + targetDeck.fxX * 480))ms" : "แตะลากบนแผ่นเพื่อใส่เอฟเฟกต์")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(targetDeck.fxEnabled ? amber : textMuted)
                }

                GeometryReader { geo in
                    ZStack {
                        // Club Grid Background
                        RoundedRectangle(cornerRadius: 12)
                            .fill(
                                LinearGradient(
                                    colors: [bgPanel, accent.opacity(targetDeck.fxEnabled ? 0.24 : 0.08)],
                                    startPoint: .bottomLeading,
                                    endPoint: .topTrailing
                                )
                            )
                        // Grid lines
                        Path { path in
                            for i in 1..<4 {
                                let x = geo.size.width * CGFloat(i) / 4
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: geo.size.height))
                            }
                            for j in 1..<3 {
                                let y = geo.size.height * CGFloat(j) / 3
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: geo.size.width, y: y))
                            }
                        }
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)

                        // Glowing Touch Crosshair
                        if targetDeck.fxEnabled {
                            let px = CGFloat(targetDeck.fxX) * geo.size.width
                            let py = CGFloat(1.0 - targetDeck.fxY) * geo.size.height
                            Circle()
                                .fill(accent.opacity(0.35))
                                .frame(width: 48, height: 48)
                                .position(x: px, y: py)
                            Circle()
                                .fill(accent)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                .position(x: px, y: py)
                        } else {
                            VStack(spacing: 4) {
                                Image(systemName: "hand.draw.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(accent.opacity(0.5))
                                Text("ลากซ้าย-ขวา: Delay Time  •  ลากขึ้น-ลง: Wet Mix")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(textMuted)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(targetDeck.fxEnabled ? accent : border, lineWidth: 1.2))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                let nx = max(0, min(1, Double(val.location.x / max(1, geo.size.width))))
                                let ny = max(0, min(1, Double(1.0 - val.location.y / max(1, geo.size.height))))
                                targetDeck.setXYFX(enabled: true, x: nx, y: ny)
                            }
                            .onEnded { _ in
                                if !fxHold {
                                    targetDeck.setXYFX(enabled: false, x: targetDeck.fxX, y: 0)
                                }
                            }
                    )
                }
                .frame(height: 132)
            }
            .padding(10)
            .background(bgDeck)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.7))

            // 8 djay Performance Pads: 4 Hot Cues + 4 Tempo-Synced Beat Loops
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("HOT CUES • DECK \(targetDeck.deckId.rawValue)")
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(textMuted)
                    Spacer()
                    Text("แตะค้างเพื่อลบ Cue")
                        .font(.system(size: 9.5))
                        .foregroundColor(textMuted)
                }
                let cueColors: [Color] = [cyanA, emerald, amber, purple]
                HStack(spacing: 7) {
                    ForEach(0..<4, id: \.self) { idx in
                        let saved = targetDeck.hotCues[idx]
                        let col = cueColors[idx]
                        Button { targetDeck.triggerHotCue(index: idx) } label: {
                            VStack(spacing: 3) {
                                Text("CUE \(idx + 1)")
                                    .font(.system(size: 11, weight: .black))
                                Text(saved != nil ? formatTime(saved!) : "SET")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(saved != nil ? col.opacity(0.28) : bgPanel)
                            .foregroundColor(saved != nil ? col : textMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(saved != nil ? col : border, lineWidth: 1))
                        }
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                            targetDeck.clearHotCue(index: idx)
                        })
                    }
                }

                HStack {
                    Text("AUTO LOOP (ซิงค์ตาม \(String(format: "%.0f", targetDeck.effectiveBPM)) BPM)")
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(textMuted)
                    Spacer()
                    if targetDeck.loopActive {
                        Button("EXIT LOOP") { targetDeck.clearLoop() }
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(crimsonB)
                    }
                }

                let beatsList: [(String, Double)] = [("1/2", 0.5), ("1 BEAT", 1), ("4 BEATS", 4), ("8 BEATS", 8)]
                HStack(spacing: 7) {
                    ForEach(beatsList, id: \.0) { label, b in
                        let active = targetDeck.loopActive && abs(targetDeck.loopBeats - b) < 0.05
                        Button { targetDeck.toggleBeatLoop(beats: b) } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "repeat").font(.system(size: 11, weight: .bold))
                                Text(label).font(.system(size: 10, weight: .black))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(active ? amber : bgPanel)
                            .foregroundColor(active ? .black : .white)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(active ? amber : border, lineWidth: 1))
                        }
                    }
                }
            }
            .padding(10)
            .background(bgDeck)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.7))
        }
    }

    private func fxDeckTab(_ title: String, id: DJDeckID, color: Color) -> some View {
        let active = (fxTargetDeck == id)
        return Button { fxTargetDeck = id } label: {
            Text(title)
                .font(.system(size: 11, weight: .black))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? color.opacity(0.24) : bgPanel)
                .foregroundColor(active ? color : textMuted)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? color : border, lineWidth: 1))
        }
    }

    // MARK: - MODE 4: djay Live Club Sampler Pads (8 Real Web Audio Synthesized Pads!)

    private var djaySamplerWorkspace: some View {
        let padColors: [Color] = [crimsonB, cyanA, amber, purple, emerald, cyanA, amber, crimsonB]
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2.fill").foregroundColor(amber)
                Text("SAMPLER VOL")
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundColor(.white)
                Slider(value: $mixer.samplerVolume, in: 0.1...1.0).tint(amber)
                Text("\(Int((mixer.samplerVolume * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(amber)
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(10)
            .background(bgDeck)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: 0.7))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Array(DJSamplerPad.allCases.enumerated()), id: \.element.id) { idx, pad in
                    let col = padColors[idx % padColors.count]
                    Button {
                        mixer.triggerSample(pad)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: pad.icon)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(col)
                                .frame(width: 34, height: 34)
                                .background(col.opacity(0.18))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pad.rawValue)
                                    .font(.system(size: 12, weight: .black))
                                    .foregroundColor(.white)
                                Text("TAP TO FIRE")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(col.opacity(0.85))
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(bgDeck)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(col.opacity(0.55), lineWidth: 1.1))
                    }
                }
            }
        }
    }

    // MARK: - 4. Always-Pinned djay Bottom Crossfader & Automix Dock

    private var pinnedCrossfaderDock: some View {
        let pctB = Int(((mixer.crossfader + 1.0) / 2.0 * 100.0).rounded())
        let pctA = 100 - pctB

        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { mixer.setCrossfader(-1.0) } label: {
                    Text("A \(pctA)%")
                        .font(.system(size: 10, weight: .black))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(mixer.crossfader <= -0.9 ? cyanA : cyanA.opacity(0.16))
                        .foregroundColor(mixer.crossfader <= -0.9 ? .black : cyanA)
                        .clipShape(Capsule())
                }

                Slider(
                    value: Binding(get: { mixer.crossfader }, set: { mixer.setCrossfader($0) }),
                    in: -1.0...1.0
                )
                .tint(mixer.crossfader < -0.15 ? cyanA : (mixer.crossfader > 0.15 ? crimsonB : .white))

                Button { mixer.setCrossfader(1.0) } label: {
                    Text("\(pctB)% B")
                        .font(.system(size: 10, weight: .black))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(mixer.crossfader >= 0.9 ? crimsonB : crimsonB.opacity(0.16))
                        .foregroundColor(mixer.crossfader >= 0.9 ? .black : crimsonB)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 6) {
                Button { mixer.setCrossfader(0.0) } label: {
                    Text("50 / 50")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(abs(mixer.crossfader) < 0.08 ? Color.white : bgPanel)
                        .foregroundColor(abs(mixer.crossfader) < 0.08 ? .black : .white)
                        .clipShape(Capsule())
                }

                Menu {
                    ForEach(DJAutomixStyle.allCases) { st in
                        Button {
                            mixer.automixStyle = st
                        } label: {
                            Label(st.rawValue, systemImage: mixer.automixStyle == st ? "checkmark" : "waveform")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.below.rectangle").font(.system(size: 10))
                        Text(mixer.automixStyle.rawValue).font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(bgPanel)
                    .foregroundColor(textMuted)
                    .clipShape(Capsule())
                }

                Button { mixer.startAutoCrossfade() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mixer.isAutoMixing ? "stop.circle.fill" : "wand.and.stars")
                            .font(.system(size: 10.5))
                        Text(mixer.isAutoMixing ? "กำลัง Automix..." : "Automix 5วิ")
                            .font(.system(size: 10.5, weight: .black))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(mixer.isAutoMixing ? amber : amber.opacity(0.2))
                    .foregroundColor(mixer.isAutoMixing ? .black : amber)
                    .clipShape(Capsule())
                }

                Button { mixer.pauseBoth() } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(bgDeck)
        .overlay(alignment: .top) {
            Rectangle().fill(border).frame(height: 0.9)
        }
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let t = Int(sec)
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

private struct DJDeckSheetItem: Identifiable {
    let deckId: DJDeckID
    var id: String { deckId.rawValue }
}

// MARK: - Parallel Stacked Frequency Waveform Row (Interactive Scrub + Cue Markers + Loop Region)

private struct DJParallelWaveformRow: View {
    @ObservedObject var deck: DJDeckEngine
    let accent: Color
    let hotCueColors: [Color]

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let progress: Double = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0
            let bars = deck.waveformBars

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.black.opacity(0.7))

                // Loop highlight window
                if deck.loopActive && deck.duration > 0 {
                    let sx = CGFloat(deck.loopStartSec / deck.duration) * w
                    let ex = CGFloat(deck.loopEndSec / deck.duration) * w
                    Rectangle()
                        .fill(Color.yellow.opacity(0.26))
                        .frame(width: max(4, ex - sx), height: h)
                        .offset(x: sx)
                }

                // Frequency waveform bars
                HStack(alignment: .center, spacing: 1) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, amp in
                        let barPos = Double(idx) / Double(max(1, bars.count))
                        let passed = barPos <= progress
                        RoundedRectangle(cornerRadius: 1)
                            .fill(passed ? accent : accent.opacity(0.32))
                            .frame(height: max(3, CGFloat(amp) * (h - 4)))
                    }
                }
                .padding(.horizontal, 2)

                // Hot Cue Flag Markers
                if deck.duration > 0 {
                    ForEach(0..<deck.hotCues.count, id: \.self) { i in
                        if let cue = deck.hotCues[i] {
                            let cx = CGFloat(max(0, min(1, cue / deck.duration))) * w
                            Rectangle()
                                .fill(hotCueColors[i % hotCueColors.count])
                                .frame(width: 2, height: h)
                                .offset(x: cx)
                        }
                    }
                }

                // Playhead Needle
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
        .frame(height: 24)
    }
}

// MARK: - Classic Algoriddim djay Vinyl Turntable Deck (Interactive Touch Scratch + Tonearm + Transport)

private struct DJTurntableDeckView: View {
    @ObservedObject var deck: DJDeckEngine
    @ObservedObject var otherDeck: DJDeckEngine
    let accent: Color
    let onPickTrack: () -> Void

    @State private var platterAngle: Double = 0
    @State private var lastDragY: CGFloat? = nil

    private let bgDeck = Color(red: 19/255, green: 20/255, blue: 26/255)
    private let bgPanel = Color(red: 28/255, green: 30/255, blue: 38/255)
    private let border = Color(red: 46/255, green: 49/255, blue: 62/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 154/255, green: 158/255, blue: 172/255)

    var body: some View {
        let progress: Double = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0

        VStack(spacing: 8) {
            // Realistic Vinyl Platter + Tonearm (Touch & Drag to Scratch!)
            ZStack {
                // Outer aluminum strobe ring
                Circle()
                    .fill(Color(white: 0.11))
                    .frame(width: 146, height: 146)
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 2))

                // Progress arc around platter rim (djay signature ring!)
                Circle()
                    .trim(from: 0, to: CGFloat(progress))
                    .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 142, height: 142)

                // Spinning Vinyl Record
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.17), Color(white: 0.05), Color(white: 0.14), Color(white: 0.04)],
                                center: .center,
                                startRadius: 20,
                                endRadius: 68
                            )
                        )
                        .frame(width: 132, height: 132)

                    // Vinyl grooves
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: 112, height: 112)
                    Circle().stroke(Color.white.opacity(0.07), lineWidth: 0.7).frame(width: 92, height: 92)
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: 74, height: 74)

                    // White DJ cue sticker strip on vinyl
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(accent)
                        .frame(width: 3.5, height: 22)
                        .offset(y: -48)

                    // Center Vinyl Label (Track Artwork)
                    if let art = deck.track?.thumbnailUrl, let url = URL(string: art), !art.isEmpty {
                        AsyncImage(url: url) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(bgPanel)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(accent.opacity(0.8), lineWidth: 1.5))
                    } else {
                        Circle()
                            .fill(bgPanel)
                            .frame(width: 56, height: 56)
                            .overlay(
                                VStack(spacing: 1) {
                                    Text("DECK \(deck.deckId.rawValue)")
                                        .font(.system(size: 9, weight: .black))
                                        .foregroundColor(accent)
                                    Text("แตะโหลด")
                                        .font(.system(size: 8))
                                        .foregroundColor(textMuted)
                                }
                            )
                    }

                    // Center spindle hole
                    Circle()
                        .fill(Color.black)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1))
                }
                .rotationEffect(.degrees(platterAngle))
                .onChange(of: deck.currentTime) { _ in
                    if deck.isPlaying && lastDragY == nil {
                        withAnimation(.linear(duration: 0.12)) {
                            platterAngle += 14 * deck.tempoRate
                        }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .onChanged { val in
                            if deck.track == nil { return }
                            if let prev = lastDragY {
                                let dy = val.location.y - prev
                                platterAngle += Double(dy) * 1.4
                                deck.scratch(byDeltaSeconds: Double(dy) * 0.045)
                            }
                            lastDragY = val.location.y
                        }
                        .onEnded { _ in
                            lastDragY = nil
                        }
                )
                .onTapGesture {
                    if deck.track == nil { onPickTrack() } else { deck.togglePlay() }
                }

                // Metallic Tonearm (swings onto record when playing!)
                VStack(spacing: 0) {
                    Circle()
                        .fill(Color(white: 0.45))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                    Rectangle()
                        .fill(Color(white: 0.65))
                        .frame(width: 2.5, height: 58)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 6, height: 10)
                }
                .rotationEffect(.degrees(deck.isPlaying ? 22 : 4), anchor: .top)
                .offset(x: 62, y: -14)
                .animation(.easeInOut(duration: 0.3), value: deck.isPlaying)
                .allowsHitTesting(false)

                if deck.isLoading {
                    ProgressView()
                        .tint(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.65))
                        .clipShape(Circle())
                }
            }
            .frame(height: 152)

            // Live Mini VU Strip
            HStack(spacing: 2) {
                ForEach(0..<10, id: \.self) { i in
                    let lit = deck.vuLevel >= Double(i + 1) / 10.0
                    let c: Color = i >= 8 ? Color.red : (i >= 6 ? amber : emerald)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lit ? c : Color.white.opacity(0.08))
                        .frame(height: 4)
                }
            }

            // djay Transport Row: PLAY + CUE
            HStack(spacing: 6) {
                Button { deck.togglePlay() } label: {
                    Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(deck.isPlaying ? accent : bgPanel)
                        .foregroundColor(deck.isPlaying ? .black : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(accent.opacity(0.7), lineWidth: 1))
                }

                Button { deck.pressMainCue() } label: {
                    Text("CUE")
                        .font(.system(size: 11.5, weight: .black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(bgPanel)
                        .foregroundColor(amber)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(amber.opacity(0.6), lineWidth: 1))
                }
            }

            // SYNC + TAP BPM + Pitch Bend (- / +)
            HStack(spacing: 4) {
                Button { deck.nudge(by: -1.5) } label: {
                    Text("◄")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 26, height: 26)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Button { deck.syncTempo(toTargetBPM: otherDeck.effectiveBPM) } label: {
                    Text("SYNC")
                        .font(.system(size: 10, weight: .black))
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(emerald.opacity(0.18))
                        .foregroundColor(emerald)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Button { deck.tapBPM() } label: {
                    Text("TAP")
                        .font(.system(size: 10, weight: .black))
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(bgPanel)
                        .foregroundColor(amber)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Button { deck.nudge(by: 1.5) } label: {
                    Text("►")
                        .font(.system(size: 10, weight: .black))
                        .frame(width: 26, height: 26)
                        .background(bgPanel)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(8)
        .background(bgDeck)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(deck.isPlaying ? accent.opacity(0.65) : border, lineWidth: deck.isPlaying ? 1.2 : 0.8)
        )
    }
}

// MARK: - DJ Track Picker Sheet (Search YouTube + Recent/Playlists + Logged-in YouTube Feed)

private struct DJTrackPickerSheet: View {
    let deckId: DJDeckID
    @ObservedObject var library: LibraryStore
    @ObservedObject var auth: YouTubeAuthService
    let onSelect: (VideoTrack) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var results: [VideoTrack] = []
    @State private var isLoading = false
    @State private var sourceTab = 0

    private let bgDark = Color(red: 12/255, green: 13/255, blue: 16/255)
    private let bgCard = Color(red: 22/255, green: 24/255, blue: 30/255)
    private let bgChip = Color(red: 36/255, green: 38/255, blue: 46/255)
    private let accent: Color
    private let textMuted = Color(red: 160/255, green: 164/255, blue: 174/255)

    init(deckId: DJDeckID, library: LibraryStore, auth: YouTubeAuthService, onSelect: @escaping (VideoTrack) -> Void) {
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

            HStack(spacing: 8) {
                sourceBtn("YouTube / แนะนำ", idx: 0)
                sourceBtn("เพลงล่าสุด & เพลย์ลิสต์", idx: 1)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if sourceTab == 0 {
                        if isLoading {
                            ProgressView().tint(accent).padding(.vertical, 40)
                        } else {
                            ForEach(results.filter { !$0.isPlaylist }) { item in
                                pickerRow(item)
                            }
                        }
                    } else {
                        let combined = (library.recentTracks + library.activePlaylist.tracks).reduce(into: [VideoTrack]()) { acc, t in
                            if !t.isPlaylist && !acc.contains(where: { $0.id == t.id }) {
                                acc.append(t)
                            }
                        }
                        if combined.isEmpty {
                            Text("ยังไม่มีเพลงในประวัติหรือเพลย์ลิสต์ ลองค้นหาจากแท็บ YouTube")
                                .font(.system(size: 13))
                                .foregroundColor(textMuted)
                                .padding(.vertical, 40)
                        } else {
                            ForEach(combined) { item in
                                pickerRow(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .background(bgDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            if results.isEmpty { loadInitialSuggestions() }
        }
    }

    private func sourceBtn(_ title: String, idx: Int) -> some View {
        Button { sourceTab = idx } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(sourceTab == idx ? accent.opacity(0.24) : bgChip)
                .foregroundColor(sourceTab == idx ? accent : .white)
                .clipShape(Capsule())
        }
    }

    private func pickerRow(_ item: VideoTrack) -> some View {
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

    private func loadInitialSuggestions() {
        isLoading = true
        Task {
            if auth.isSignedIn, let yt = try? await YouTubeSearchService.fetchBrowseFeed(browseId: "FEwhat_to_watch"), !yt.isEmpty {
                results = yt
            } else {
                results = (try? await YouTubeSearchService.search(query: "edm remix club dj mix 2026")) ?? []
            }
            isLoading = false
        }
    }

    private func runSearch() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        sourceTab = 0
        isLoading = true
        Task {
            if let vid = YouTubeSearchService.extractVideoId(from: q) {
                let direct = VideoTrack(id: vid, title: "YouTube Track", channel: "YouTube")
                onSelect(direct)
                dismiss()
                return
            }
            results = (try? await YouTubeSearchService.search(query: q)) ?? []
            isLoading = false
        }
    }
}
