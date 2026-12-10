import SwiftUI

struct DJMixerView: View {
    @ObservedObject var mixer: DJMixerController
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var auth: YouTubeAuthService

    @State private var pickerTargetDeck: DJDeckID? = nil

    private let bgDark = Color(red: 12/255, green: 12/255, blue: 15/255)
    private let bgCard = Color(red: 21/255, green: 21/255, blue: 26/255)
    private let bgChip = Color(red: 34/255, green: 34/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 56/255)
    private let cyanA = Color(red: 6/255, green: 182/255, blue: 212/255)
    private let crimsonB = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 162/255, green: 162/255, blue: 172/255)

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                consoleHeader

                // DECK A (Cyan)
                DJDeckCardView(
                    deck: mixer.deckA,
                    otherDeck: mixer.deckB,
                    accent: cyanA,
                    onPickTrack: { pickerTargetDeck = .a }
                )

                // CENTER CROSSFADER CONSOLE
                crossfaderConsole

                // DECK B (Crimson)
                DJDeckCardView(
                    deck: mixer.deckB,
                    otherDeck: mixer.deckA,
                    accent: crimsonB,
                    onPickTrack: { pickerTargetDeck = .b }
                )
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 22)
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

    // MARK: - Top Master Console Header

    private var consoleHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "dial.high.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(cyanA)
                Text("KONG DJ")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("2-DECK")
                    .font(.system(size: 9.5, weight: .heavy))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(crimsonB.opacity(0.22))
                    .foregroundColor(crimsonB)
                    .clipShape(Capsule())
            }

            Spacer()

            if let cur = player.currentTrack, !cur.isPlaylist, mixer.deckA.track == nil {
                Button {
                    player.pause()
                    mixer.deckA.loadTrack(cur, autoPlay: false)
                    player.showToast("ดึงเพลงที่ฟังอยู่เข้า Deck A แล้ว")
                } label: {
                    Label("ดึงเข้า A", systemImage: "arrow.down.to.line")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(cyanA.opacity(0.2))
                        .foregroundColor(cyanA)
                        .clipShape(Capsule())
                }
            }

            Button {
                mixer.pauseBoth()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill").font(.system(size: 10))
                    Text("หยุดคู่").font(.system(size: 11, weight: .bold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(bgChip)
                .foregroundColor(.white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(border, lineWidth: 0.7))
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Center Crossfader Console

    private var crossfaderConsole: some View {
        let pctB = Int(((mixer.crossfader + 1.0) / 2.0 * 100.0).rounded())
        let pctA = 100 - pctB

        return VStack(spacing: 10) {
            HStack {
                Text("DECK A  \(pctA)%")
                    .font(.system(size: 11, weight: .heavy))
                    .monospacedDigit()
                    .foregroundColor(cyanA)

                Spacer()

                Text("CROSSFADER")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundColor(textMuted)

                Spacer()

                Text("\(pctB)%  DECK B")
                    .font(.system(size: 11, weight: .heavy))
                    .monospacedDigit()
                    .foregroundColor(crimsonB)
            }

            HStack(spacing: 8) {
                Text("A")
                    .font(.system(size: 12, weight: .black))
                    .foregroundColor(cyanA)
                Slider(
                    value: Binding(
                        get: { mixer.crossfader },
                        set: { mixer.setCrossfader($0) }
                    ),
                    in: -1.0...1.0
                )
                .tint(mixer.crossfader < -0.1 ? cyanA : (mixer.crossfader > 0.1 ? crimsonB : .white))
                Text("B")
                    .font(.system(size: 12, weight: .black))
                    .foregroundColor(crimsonB)
            }

            HStack(spacing: 7) {
                snapBtn("◀ A ล้วน", active: mixer.crossfader <= -0.95, tint: cyanA) {
                    mixer.setCrossfader(-1.0)
                }
                snapBtn("50 / 50", active: abs(mixer.crossfader) < 0.08, tint: .white) {
                    mixer.setCrossfader(0.0)
                }
                snapBtn("B ล้วน ▶", active: mixer.crossfader >= 0.95, tint: crimsonB) {
                    mixer.setCrossfader(1.0)
                }
                Button {
                    mixer.startAutoCrossfade()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mixer.isAutoMixing ? "stop.circle.fill" : "wand.and.stars")
                            .font(.system(size: 11))
                        Text(mixer.isAutoMixing ? "กำลังเฟด" : "Auto-Mix")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(mixer.isAutoMixing ? amberFg : amberFg.opacity(0.18))
                    .foregroundColor(mixer.isAutoMixing ? .black : amberFg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(12)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    LinearGradient(colors: [cyanA.opacity(0.55), border, crimsonB.opacity(0.55)], startPoint: .leading, endPoint: .trailing),
                    lineWidth: 1.1
                )
        )
    }

    private func snapBtn(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? tint.opacity(0.26) : bgChip)
                .foregroundColor(active ? tint : .white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? tint.opacity(0.7) : Color.clear, lineWidth: 1))
        }
    }
}

private struct DJDeckSheetItem: Identifiable {
    let deckId: DJDeckID
    var id: String { deckId.rawValue }
}

// MARK: - Single Pro Deck Card (Vinyl Jog + VU + Transport + Hot Cues + Loop + 3-Band EQ + BPM Tempo)

private struct DJDeckCardView: View {
    @ObservedObject var deck: DJDeckEngine
    @ObservedObject var otherDeck: DJDeckEngine
    let accent: Color
    let onPickTrack: () -> Void

    @State private var showEQSection = true
    @State private var isScrubbing = false
    @State private var scrubSec: Double = 0
    @State private var platterAngle: Double = 0

    private let bgCard = Color(red: 21/255, green: 21/255, blue: 26/255)
    private let bgSub = Color(red: 30/255, green: 30/255, blue: 37/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 56/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 162/255, green: 162/255, blue: 172/255)

    var body: some View {
        VStack(spacing: 10) {
            // 1. Deck Header + Pick Track
            HStack(spacing: 8) {
                Text("DECK \(deck.deckId.rawValue)")
                    .font(.system(size: 11, weight: .black))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(accent)
                    .foregroundColor(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 1) {
                    Text(deck.track?.title ?? "ยังไม่ได้เลือกเพลง")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(deck.track == nil ? textMuted : .white)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f BPM", deck.effectiveBPM))
                            .font(.system(size: 10.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(accent)
                        let pct = Int(((deck.tempoRate - 1.0) * 100.0).rounded())
                        Text(pct == 0 ? "0%" : (pct > 0 ? "+\(pct)%" : "\(pct)%"))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(textMuted)
                        if deck.webAudioActive {
                            Text("DSP")
                                .font(.system(size: 8.5, weight: .black))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(emeraldFg.opacity(0.2))
                                .foregroundColor(emeraldFg)
                                .clipShape(Capsule())
                        }
                    }
                }

                Spacer(minLength: 4)

                Button(action: onPickTrack) {
                    HStack(spacing: 4) {
                        Image(systemName: "music.note.list").font(.system(size: 11))
                        Text(deck.track == nil ? "เลือกเพลง" : "เปลี่ยน").font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.18))
                    .foregroundColor(accent)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(accent.opacity(0.55), lineWidth: 0.9))
                }
            }

            // 2. Vinyl Jog Wheel + VU Meter + Transport
            HStack(spacing: 12) {
                // Spinning Vinyl Jog Wheel
                VStack(spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color(white: 0.16), Color(white: 0.06), Color(white: 0.14), Color(white: 0.05)],
                                    center: .center,
                                    startRadius: 12,
                                    endRadius: 42
                                )
                            )
                            .frame(width: 82, height: 82)
                            .overlay(Circle().stroke(deck.isPlaying ? accent : border, lineWidth: 2))

                        // Vinyl groove ring + position needle marker
                        Circle()
                            .stroke(Color.white.opacity(0.1), lineWidth: 1)
                            .frame(width: 64, height: 64)
                        Rectangle()
                            .fill(accent)
                            .frame(width: 3, height: 14)
                            .offset(y: -31)

                        // Center Album Art
                        if let art = deck.track?.thumbnailUrl, let url = URL(string: art), !art.isEmpty {
                            AsyncImage(url: url) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Circle().fill(bgSub)
                                }
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.black, lineWidth: 2))
                        } else {
                            Circle()
                                .fill(bgSub)
                                .frame(width: 38, height: 38)
                                .overlay(
                                    Text(deck.deckId.rawValue)
                                        .font(.system(size: 14, weight: .black))
                                        .foregroundColor(accent)
                                )
                        }

                        if deck.isLoading {
                            ProgressView().tint(.white).scaleEffect(0.85)
                        }
                    }
                    .rotationEffect(.degrees(platterAngle))
                    .onChange(of: deck.currentTime) { _ in
                        if deck.isPlaying {
                            withAnimation(.linear(duration: 0.15)) {
                                platterAngle += 18 * deck.tempoRate
                            }
                        }
                    }
                    .onTapGesture { deck.togglePlay() }

                    // Jog Nudge -2s / +2s
                    HStack(spacing: 4) {
                        Button { deck.nudge(by: -2.0) } label: {
                            Text("-2s")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(bgSub)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                        Button { deck.nudge(by: 2.0) } label: {
                            Text("+2s")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(bgSub)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                }

                // Right Column: VU Meter + Transport + Cues + Loops
                VStack(spacing: 8) {
                    // Live LED VU Meter Bar
                    HStack(spacing: 2.5) {
                        ForEach(0..<14, id: \.self) { idx in
                            let threshold = Double(idx + 1) / 14.0
                            let lit = deck.vuLevel >= threshold
                            let segColor: Color = idx >= 11 ? Color.red : (idx >= 8 ? amberFg : emeraldFg)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(lit ? segColor : Color.white.opacity(0.08))
                                .frame(height: 6)
                        }
                    }

                    // Primary Transport Row: PLAY + CUE + TAP BPM + SYNC
                    HStack(spacing: 6) {
                        Button { deck.togglePlay() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                                Text(deck.isPlaying ? "PAUSE" : "PLAY")
                                    .font(.system(size: 11, weight: .black))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(deck.isPlaying ? accent : bgSub)
                            .foregroundColor(deck.isPlaying ? .black : .white)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(accent.opacity(0.6), lineWidth: 1))
                        }

                        Button { deck.tapBPM() } label: {
                            Text("TAP")
                                .font(.system(size: 11, weight: .heavy))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(bgSub)
                                .foregroundColor(amberFg)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(amberFg.opacity(0.45), lineWidth: 0.9))
                        }

                        Button { deck.syncTempo(toTargetBPM: otherDeck.effectiveBPM) } label: {
                            Text("SYNC")
                                .font(.system(size: 11, weight: .heavy))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(bgSub)
                                .foregroundColor(emeraldFg)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(emeraldFg.opacity(0.45), lineWidth: 0.9))
                        }
                    }

                    // Hot Cues (1, 2, 3) + Loop (4s, 8s)
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { i in
                            let saved = deck.hotCues[i] != nil
                            Button { deck.triggerHotCue(index: i) } label: {
                                Text(saved ? "C\(i + 1) ●" : "C\(i + 1)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(saved ? accent.opacity(0.28) : bgSub)
                                    .foregroundColor(saved ? accent : textMuted)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(saved ? accent : border, lineWidth: 0.8))
                            }
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                                deck.clearHotCue(index: i)
                            })
                        }

                        loopBtn(seconds: 4)
                        loopBtn(seconds: 8)
                    }
                }
            }

            // 3. Seekbar
            if deck.duration > 0 {
                let maxD = max(1.0, deck.duration)
                let cur = min(maxD, max(0, deck.currentTime))
                HStack(spacing: 8) {
                    Text(formatTime(isScrubbing ? scrubSec : cur))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubSec : cur },
                            set: { scrubSec = $0 }
                        ),
                        in: 0...maxD,
                        onEditingChanged: { editing in
                            if editing {
                                scrubSec = cur
                                isScrubbing = true
                            } else {
                                isScrubbing = false
                                deck.seek(to: scrubSec)
                            }
                        }
                    )
                    .tint(accent)
                    Text("-\(formatTime(max(0, maxD - (isScrubbing ? scrubSec : cur))))")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(textMuted)
                }
            }

            // 4. Collapsible EQ (Bass / Mid / High) + Channel Vol + Tempo BPM
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showEQSection.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: showEQSection ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                        Text("EQ (Bass/Mid/High) • จังหวะ BPM")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(textMuted)
                }
                Spacer()
                if showEQSection {
                    Button("รีเซ็ต EQ") { deck.resetEQ() }
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(accent)
                }
            }

            if showEQSection {
                VStack(spacing: 7) {
                    eqSliderRow(
                        label: "BASS",
                        value: deck.eqLowDb,
                        tint: accent,
                        onChange: { deck.setEQLow($0) },
                        onKill: { deck.setEQLow(deck.eqLowDb <= -15 ? 0 : -18) }
                    )
                    eqSliderRow(
                        label: "MID",
                        value: deck.eqMidDb,
                        tint: amberFg,
                        onChange: { deck.setEQMid($0) },
                        onKill: { deck.setEQMid(deck.eqMidDb <= -15 ? 0 : -18) }
                    )
                    eqSliderRow(
                        label: "HIGH",
                        value: deck.eqHighDb,
                        tint: emeraldFg,
                        onChange: { deck.setEQHigh($0) },
                        onKill: { deck.setEQHigh(deck.eqHighDb <= -15 ? 0 : -18) }
                    )

                    // Channel Volume Gain
                    HStack(spacing: 8) {
                        Text("VOL")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(width: 38, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { deck.deckGain },
                                set: { deck.setDeckGain($0) }
                            ),
                            in: 0...1
                        )
                        .tint(.white)
                        Text("\(Int((deck.deckGain * 100).rounded()))%")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(textMuted)
                            .frame(width: 40, alignment: .trailing)
                    }

                    // Tempo / Pitch BPM Slider + Reset 0% + Key Lock
                    HStack(spacing: 6) {
                        Text("BPM")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(accent)
                            .frame(width: 32, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { deck.tempoRate },
                                set: { deck.setTempoRate($0) }
                            ),
                            in: 0.75...1.25
                        )
                        .tint(accent)
                        Button { deck.setTempoRate(1.0) } label: {
                            Text("0%")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(abs(deck.tempoRate - 1.0) < 0.008 ? accent.opacity(0.25) : bgSub)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        Button { deck.toggleKeyLock() } label: {
                            Text("KEY")
                                .font(.system(size: 9.5, weight: .heavy))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(deck.keyLock ? emeraldFg.opacity(0.24) : bgSub)
                                .foregroundColor(deck.keyLock ? emeraldFg : textMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .padding(9)
                .background(bgSub.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(11)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(deck.isPlaying ? accent.opacity(0.7) : border, lineWidth: deck.isPlaying ? 1.3 : 0.8)
        )
    }

    private func loopBtn(seconds: Double) -> some View {
        let active = deck.loopActive && abs(deck.loopLengthSec - seconds) < 0.1
        return Button { deck.toggleLoop(lengthSec: seconds) } label: {
            Text("\(Int(seconds))s↻")
                .font(.system(size: 10.5, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(active ? amberFg : bgSub)
                .foregroundColor(active ? .black : textMuted)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? amberFg : border, lineWidth: 0.8))
        }
    }

    private func eqSliderRow(
        label: String,
        value: Double,
        tint: Color,
        onChange: @escaping (Double) -> Void,
        onKill: @escaping () -> Void
    ) -> some View {
        let isKilled = value <= -15
        return HStack(spacing: 8) {
            Button(action: onKill) {
                Text(label)
                    .font(.system(size: 9.5, weight: .heavy))
                    .frame(width: 38)
                    .padding(.vertical, 3)
                    .background(isKilled ? Color.red.opacity(0.3) : bgSub)
                    .foregroundColor(isKilled ? Color.red : tint)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            Slider(
                value: Binding(get: { value }, set: { onChange($0) }),
                in: -18...12
            )
            .tint(tint)
            let rounded = Int(value.rounded())
            Text(rounded > 0 ? "+\(rounded)dB" : "\(rounded)dB")
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .foregroundColor(rounded == 0 ? textMuted : tint)
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let t = Int(sec)
        return String(format: "%d:%02d", t / 60, t % 60)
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
    @State private var sourceTab = 0 // 0 = ค้นหา/แนะนำ, 1 = เพลงล่าสุด & เพลย์ลิสต์

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 30/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 44/255)
    private let accent: Color
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    init(deckId: DJDeckID, library: LibraryStore, auth: YouTubeAuthService, onSelect: @escaping (VideoTrack) -> Void) {
        self.deckId = deckId
        self.library = library
        self.auth = auth
        self.onSelect = onSelect
        self.accent = deckId == .a
            ? Color(red: 6/255, green: 182/255, blue: 212/255)
            : Color(red: 249/255, green: 36/255, blue: 60/255)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("เลือกเพลงเข้า DECK \(deckId.rawValue)")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(accent)
                Spacer()
                Button("ปิด") { dismiss() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(textMuted)
            }
            .padding(14)

            // Search bar
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(textMuted)
                    TextField("ค้นหาเพลง EDM / รีมิกซ์ / ชื่อเพลง...", text: $searchText)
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

            // Source switcher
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
