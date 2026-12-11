import SwiftUI
import UIKit

// Shared Hot Cue Color Palette (rekordbox / Serato 8-pad standard)
enum MixCuePalette {
    static let colors: [Color] = [
        Color(red: 0/255, green: 212/255, blue: 255/255),   // C1 Cyan
        Color(red: 52/255, green: 211/255, blue: 153/255),  // C2 Emerald
        Color(red: 251/255, green: 191/255, blue: 36/255),  // C3 Amber
        Color(red: 168/255, green: 85/255, blue: 247/255),  // C4 Purple
        Color(red: 255/255, green: 45/255, blue: 85/255),   // C5 Crimson
        Color(red: 59/255, green: 130/255, blue: 246/255),  // C6 Royal Blue
        Color(red: 249/255, green: 115/255, blue: 22/255),  // C7 Orange
        Color(red: 236/255, green: 72/255, blue: 153/255)   // C8 Hot Pink
    ]
}

// MARK: - 1. Pioneer rekordbox CDJ-3000 4-Beat Phase Meter Bar

struct MixPhaseMeterBar: View {
    @ObservedObject var deckA: KongMixDeck
    @ObservedObject var deckB: KongMixDeck
    let accentA: Color
    let accentB: Color

    private func beatIndex(for deck: KongMixDeck) -> Int {
        guard deck.track != nil else { return -1 }
        let spb = 60.0 / max(60.0, deck.effectiveBPM)
        return Int(floor(deck.currentTime / spb)) % 4
    }

    private func beatFrac(for deck: KongMixDeck) -> Double {
        let spb = 60.0 / max(60.0, deck.effectiveBPM)
        return (deck.currentTime / spb).truncatingRemainder(dividingBy: 1.0)
    }

    private func phaseDelta() -> Double {
        let fA = beatFrac(for: deckA)
        let fB = beatFrac(for: deckB)
        var d = fB - fA
        if d > 0.5 { d -= 1.0 }
        if d < -0.5 { d += 1.0 }
        return d
    }

    var body: some View {
        let bA = beatIndex(for: deckA)
        let bB = beatIndex(for: deckB)
        let bpmDiff = abs(deckA.effectiveBPM - deckB.effectiveBPM)
        let locked = (deckA.track != nil && deckB.track != nil && bpmDiff < 0.8)
        let delta = phaseDelta()

        HStack(spacing: 6) {
            // Deck A 4-beat boxes
            HStack(spacing: 2.5) {
                Text("A")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(accentA)
                ForEach(0..<4, id: \.self) { idx in
                    let lit = (bA == idx && deckA.isPlaying)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(lit ? (idx == 0 ? Color.white : accentA) : accentA.opacity(0.16))
                        .frame(width: idx == 0 ? 15 : 11, height: 6)
                }
            }

            // Center Phase Offset Strip (rekordbox style!)
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let mid = w / 2
                let markerX = mid + CGFloat(delta) * (w * 0.85)
                ZStack {
                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 4)
                    Rectangle().fill(Color.white.opacity(0.5)).frame(width: 1.5, height: 8)
                    if deckA.isPlaying && deckB.isPlaying {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(abs(delta) < 0.12 ? Color(red: 52/255, green: 211/255, blue: 153/255) : Color(red: 251/255, green: 191/255, blue: 36/255))
                            .frame(width: 8, height: 7)
                            .position(x: max(4, min(w - 4, markerX)), y: geo.size.height / 2)
                    }
                }
            }
            .frame(height: 10)

            // Sync Lock Badge
            Text(locked ? "PHASE SYNC" : String(format: "Δ%.1f", bpmDiff))
                .font(.system(size: 7.5, weight: .black))
                .monospacedDigit()
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(locked ? Color(red: 52/255, green: 211/255, blue: 153/255).opacity(0.2) : Color.white.opacity(0.07))
                .foregroundColor(locked ? Color(red: 52/255, green: 211/255, blue: 153/255) : Color(white: 0.6))
                .clipShape(Capsule())

            // Deck B 4-beat boxes
            HStack(spacing: 2.5) {
                ForEach(0..<4, id: \.self) { idx in
                    let lit = (bB == idx && deckB.isPlaying)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(lit ? (idx == 0 ? Color.white : accentB) : accentB.opacity(0.16))
                        .frame(width: idx == 0 ? 15 : 11, height: 6)
                }
                Text("B")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(accentB)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - 2. Pioneer rekordbox 3-Band RGB Scrolling Waveform (60fps Canvas + Hot Cues + Loop + Beatgrid)

struct MixRGBScrollingWaveform: View {
    @ObservedObject var deckA: KongMixDeck
    @ObservedObject var deckB: KongMixDeck
    let accentA: Color
    let accentB: Color
    let rgbMode: Bool

    var body: some View {
        Canvas { ctx, size in
            let midX = size.width / 2
            let halfH = size.height / 2

            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 7/255, green: 8/255, blue: 12/255)))
            ctx.stroke(
                Path { p in
                    p.move(to: CGPoint(x: 0, y: halfH))
                    p.addLine(to: CGPoint(x: size.width, y: halfH))
                },
                with: .color(Color.white.opacity(0.14)),
                lineWidth: 0.7
            )

            drawLane(ctx: &ctx, size: size, yTop: 0, laneH: halfH, deck: deckA, deckColor: accentA)
            drawLane(ctx: &ctx, size: size, yTop: halfH, laneH: halfH, deck: deckB, deckColor: accentB)

            // Iconic Center Red Playhead Line + Top/Bottom Diamond Caps
            ctx.stroke(
                Path { p in
                    p.move(to: CGPoint(x: midX, y: 0))
                    p.addLine(to: CGPoint(x: midX, y: size.height))
                },
                with: .color(Color(red: 1, green: 0.22, blue: 0.3)),
                lineWidth: 2
            )
        }
        .frame(height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.14), lineWidth: 0.8))
    }

    private func drawLane(
        ctx: inout GraphicsContext,
        size: CGSize,
        yTop: CGFloat,
        laneH: CGFloat,
        deck: KongMixDeck,
        deckColor: Color
    ) {
        let midX = size.width / 2
        let yCenter = yTop + laneH * 0.5
        let maxAmp = laneH * 0.44
        let pxPerSec: CGFloat = 28.0
        let cur = deck.currentTime
        let dur = max(1.0, deck.duration > 0 ? deck.duration : 180.0)
        let slices = deck.waveformSlices
        guard !slices.isEmpty else { return }

        // Yellow Loop Region Overlay
        if deck.loopActive && deck.loopEndSec > deck.loopStartSec {
            let x1 = midX + CGFloat(deck.loopStartSec - cur) * pxPerSec
            let x2 = midX + CGFloat(deck.loopEndSec - cur) * pxPerSec
            let clamped1 = max(0, min(size.width, x1))
            let clamped2 = max(0, min(size.width, x2))
            if clamped2 > clamped1 {
                let rect = CGRect(x: clamped1, y: yTop, width: clamped2 - clamped1, height: laneH)
                ctx.fill(Path(rect), with: .color(Color(red: 251/255, green: 191/255, blue: 36/255).opacity(0.20)))
            }
        }

        // Beatgrid vertical markers synced to effectiveBPM
        let secPerBeat = 60.0 / max(60.0, deck.effectiveBPM)
        let visibleSec = Double(size.width / pxPerSec) * 0.55
        let firstBeat = Int(floor(max(0, cur - visibleSec) / secPerBeat))
        let lastBeat = Int(ceil((cur + visibleSec) / secPerBeat))
        for b in firstBeat...max(firstBeat, lastBeat) {
            let t = Double(b) * secPerBeat
            let x = midX + CGFloat(t - cur) * pxPerSec
            if x < 0 || x > size.width { continue }
            let isDownbeat = (b % 4 == 0)
            ctx.stroke(
                Path { p in
                    p.move(to: CGPoint(x: x, y: yTop + 1))
                    p.addLine(to: CGPoint(x: x, y: yTop + laneH - 1))
                },
                with: .color(isDownbeat ? Color.red.opacity(0.35) : Color.white.opacity(0.08)),
                lineWidth: isDownbeat ? 1.1 : 0.5
            )
        }

        // 3-Band RGB Waveform (rekordbox: Blue=Bass, Amber=Mid/Vocal, White/Cyan=High)
        let stepPx: CGFloat = 3.5
        var x: CGFloat = 0
        while x < size.width {
            let t = cur + Double((x - midX) / pxPerSec)
            if t >= 0 && t <= dur {
                let norm = t / dur
                let idx = min(slices.count - 1, max(0, Int(norm * Double(slices.count))))
                let s = slices[idx]
                let micro = 0.78 + 0.22 * abs(sin(t * 7.8))
                let playedOpacity: Double = (x <= midX) ? 0.96 : 0.52

                if rgbMode {
                    // Layer 1: Deep Blue Bass
                    let hL = max(2.0, CGFloat(s.low * micro) * maxAmp * 2.0)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: x, y: yCenter - hL / 2, width: 2.4, height: hL), cornerRadius: 0.8),
                        with: .color(Color(red: 36/255, green: 118/255, blue: 255/255).opacity(playedOpacity))
                    )
                    // Layer 2: Warm Amber Mid / Vocal
                    let hM = max(1.5, CGFloat(s.mid * micro) * maxAmp * 1.45)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: x, y: yCenter - hM / 2, width: 2.0, height: hM), cornerRadius: 0.8),
                        with: .color(Color(red: 255/255, green: 162/255, blue: 42/255).opacity(playedOpacity * 0.92))
                    )
                    // Layer 3: Crisp White/Cyan Highs
                    let hH = max(1.0, CGFloat(s.high * micro) * maxAmp * 0.85)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: x, y: yCenter - hH / 2, width: 1.6, height: hH), cornerRadius: 0.6),
                        with: .color(Color(red: 200/255, green: 245/255, blue: 255/255).opacity(playedOpacity * 0.88))
                    )
                } else {
                    let h = max(2.5, CGFloat(s.peak * micro) * maxAmp * 2.0)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: x, y: yCenter - h / 2, width: 2.4, height: h), cornerRadius: 0.8),
                        with: .color(deckColor.opacity(playedOpacity))
                    )
                }
            }
            x += stepPx
        }

        // Colored Hot Cue Vertical Pins on Waveform!
        for (idx, cueSec) in deck.hotCues.enumerated() {
            guard let t = cueSec else { continue }
            let x = midX + CGFloat(t - cur) * pxPerSec
            if x < 0 || x > size.width { continue }
            let col = MixCuePalette.colors[idx % MixCuePalette.colors.count]
            ctx.stroke(
                Path { p in
                    p.move(to: CGPoint(x: x, y: yTop))
                    p.addLine(to: CGPoint(x: x, y: yTop + laneH))
                },
                with: .color(col),
                lineWidth: 1.6
            )
            ctx.fill(Path(CGRect(x: x - 3, y: yTop, width: 6, height: 4)), with: .color(col))
        }
    }
}

// MARK: - 3. RGB Full-Track Overview Strip (With Hot Cue Pins & Loop Highlight)

struct MixRGBOverviewStrip: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let rgbMode: Bool

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let progress = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0

            ZStack(alignment: .leading) {
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.white.opacity(0.06)))
                    let slices = deck.waveformSlices
                    if !slices.isEmpty {
                        let barW = max(1.2, size.width / CGFloat(slices.count))
                        for (i, s) in slices.enumerated() {
                            let x = CGFloat(i) * barW
                            let normPos = Double(i) / Double(slices.count)
                            let played = normPos <= progress
                            let barH = max(2, CGFloat(s.peak) * size.height * 0.92)
                            let col: Color
                            if rgbMode {
                                if s.low >= s.mid && s.low >= s.high {
                                    col = Color(red: 40/255, green: 130/255, blue: 255/255)
                                } else if s.mid >= s.high {
                                    col = Color(red: 255/255, green: 168/255, blue: 48/255)
                                } else {
                                    col = Color(red: 195/255, green: 245/255, blue: 255/255)
                                }
                            } else {
                                col = accent
                            }
                            ctx.fill(
                                Path(CGRect(x: x, y: (size.height - barH) / 2, width: max(1, barW - 0.5), height: barH)),
                                with: .color(col.opacity(played ? 0.95 : 0.38))
                            )
                        }
                    }

                    // Hot Cue Dots
                    if deck.duration > 0 {
                        for (idx, cueSec) in deck.hotCues.enumerated() {
                            guard let t = cueSec else { continue }
                            let cx = CGFloat(t / deck.duration) * size.width
                            let col = MixCuePalette.colors[idx % MixCuePalette.colors.count]
                            ctx.fill(Path(CGRect(x: cx - 1, y: 0, width: 2.2, height: size.height)), with: .color(col))
                        }
                    }
                }

                if deck.loopActive && deck.duration > 0 {
                    let sx = CGFloat(deck.loopStartSec / deck.duration) * w
                    let ex = CGFloat(deck.loopEndSec / deck.duration) * w
                    Rectangle().fill(Color.yellow.opacity(0.45)).frame(width: max(3, ex - sx), height: h).offset(x: sx)
                }

                // White Playhead Needle
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: h)
                    .offset(x: max(0, min(w - 2, CGFloat(progress) * w)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 3.5))
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard deck.duration > 0 else { return }
                        let ratio = max(0, min(1, Double(val.location.x / w)))
                        deck.seek(to: ratio * deck.duration)
                    }
            )
        }
        .frame(height: 12)
    }
}

// MARK: - 4. Algoriddim djay-Style Real-Time 3-Stem Isolator Panel (VOCAL / DRUMS / BASS)

struct MixStemsPanel: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color

    private let bgPanel = Color(red: 26/255, green: 28/255, blue: 37/255)
    private let cyan = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let purple = Color(red: 168/255, green: 85/255, blue: 247/255)
    private let orange = Color(red: 249/255, green: 115/255, blue: 22/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Label("STEMS • \(deck.deckId.rawValue)", systemImage: "waveform.path.ecg")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundColor(accent)
                Spacer()
                ForEach(MixStemPreset.allCases) { p in
                    Button {
                        deck.applyStemPreset(p)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Text(p.rawValue)
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(bgPanel)
                            .foregroundColor(.white.opacity(0.9))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                    }
                }
            }

            // 3 Big Glowing Interactive Stem Pads
            HStack(spacing: 6) {
                stemPad(
                    title: "VOCAL",
                    thai: "เสียงร้อง",
                    icon: "mic.fill",
                    isOn: deck.stemVocalOn,
                    color: cyan
                ) {
                    deck.toggleStemVocal()
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }

                stemPad(
                    title: "DRUMS",
                    thai: "กลอง/ไฮแฮท",
                    icon: "metronome.fill",
                    isOn: deck.stemDrumsOn,
                    color: purple
                ) {
                    deck.toggleStemDrums()
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }

                stemPad(
                    title: "BASS",
                    thai: "เบส/ซับ",
                    icon: "speaker.wave.3.fill",
                    isOn: deck.stemBassOn,
                    color: orange
                ) {
                    deck.toggleStemBass()
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
            }
            .frame(maxHeight: .infinity)

            if !deck.webAudioActive && deck.track != nil {
                Text("โหมดสตรีม HLS — โหลดเพลง .m4a เพื่อแยก Stems เต็มรูปแบบ")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(.gray)
            } else {
                Text(deck.anyStemModified ? "กำลังแยกเสียง Stems สด (แตะ FULL เพื่อคืนค่าทั้งหมด)" : "แตะปิดเสียงร้อง / กลอง / เบส เพื่อทำ Mashup สดทันที")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(deck.anyStemModified ? emerald : .gray)
                    .lineLimit(1)
            }
        }
    }

    private func stemPad(
        title: String,
        thai: String,
        icon: String,
        isOn: Bool,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                Text(title)
                    .font(.system(size: 10.5, weight: .black))
                Text(isOn ? thai : "MUTED")
                    .font(.system(size: 8.5, weight: .bold))
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 8)
            .background(isOn ? color.opacity(0.24) : Color.black.opacity(0.45))
            .foregroundColor(isOn ? color : Color.gray.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isOn ? color : Color.white.opacity(0.1), lineWidth: isOn ? 1.5 : 0.8)
            )
        }
    }
}

// MARK: - 5. Hybrid djay Vinyl + Pioneer CDJ-3000 Jog Platter (With Remaining Time HUD & Real-Time PCM Scratch!)

struct MixProJogPlatter: View {
    @ObservedObject var deck: KongMixDeck
    let accent: Color
    let size: CGFloat
    let onEmptyTap: () -> Void

    @State private var angle: Double = 0
    @State private var lastTouchRad: Double? = nil
    @State private var isScratchGestureActive: Bool = false

    private func formatRemain(_ sec: Double) -> String {
        guard sec.isFinite && sec > 0 else { return "0:00" }
        let t = Int(sec)
        return String(format: "-%d:%02d", t / 60, t % 60)
    }

    var body: some View {
        let progress = deck.duration > 0 ? max(0, min(1, deck.currentTime / deck.duration)) : 0
        let recordSize = size * 0.90
        let labelSize = size * 0.42

        return ZStack {
            // Outer Brushed Metal CDJ Jog Rim
            Circle()
                .fill(Color(white: 0.10))
                .frame(width: size, height: size)
                .overlay(
                    Circle().stroke(
                        deck.isNearEnd ? Color.red.opacity(0.85) : (deck.isPlaying ? accent.opacity(0.45) : Color.white.opacity(0.12)),
                        lineWidth: 2.2
                    )
                )

            // Progress Arc Ring (glows red in last 30s like a real Pioneer CDJ!)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(deck.isNearEnd ? Color.red : accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: size - 4, height: size - 4)

            // Rotating Vinyl Platter + Grooves + Album Label
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(white: 0.17), Color(white: 0.05), Color(white: 0.13), Color(white: 0.04)],
                        center: .center,
                        startRadius: labelSize * 0.4,
                        endRadius: recordSize * 0.5
                    ))
                    .frame(width: recordSize, height: recordSize)

                Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: recordSize * 0.86, height: recordSize * 0.86)
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 0.7).frame(width: recordSize * 0.72, height: recordSize * 0.72)
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.7).frame(width: recordSize * 0.58, height: recordSize * 0.58)

                // Illuminated Slipmat Position Needle (CDJ style)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isScratchGestureActive ? Color.white : accent)
                    .frame(width: 3.5, height: recordSize * 0.16)
                    .offset(y: -recordSize * 0.36)

                if let art = deck.track?.thumbnailUrl, let url = URL(string: art), !art.isEmpty {
                    AsyncImage(url: url) { phase in
                        if case .success(let img) = phase { img.resizable().scaledToFill() }
                        else { Circle().fill(Color(white: 0.15)) }
                    }
                    .frame(width: labelSize, height: labelSize)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(accent.opacity(0.85), lineWidth: 1.5))
                } else {
                    Circle()
                        .fill(Color(white: 0.14))
                        .frame(width: labelSize, height: labelSize)
                        .overlay(
                            VStack(spacing: 1) {
                                Text("DECK \(deck.deckId.rawValue)")
                                    .font(.system(size: 9.5, weight: .black))
                                    .foregroundColor(accent)
                                Text("แตะโหลด")
                                    .font(.system(size: 8))
                                    .foregroundColor(.gray)
                            }
                        )
                }
            }
            .rotationEffect(.degrees(angle))
            .onChange(of: deck.currentTime) { _ in
                if deck.isBackspinning {
                    withAnimation(.linear(duration: 0.05)) { angle -= 44 }
                } else if deck.isPlaying && !isScratchGestureActive {
                    withAnimation(.linear(duration: 0.12)) { angle += 14 * deck.tempoRate }
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { val in
                        guard deck.track != nil else { return }
                        if !isScratchGestureActive {
                            isScratchGestureActive = true
                            deck.beginScratch()
                        }
                        let cx = recordSize / 2
                        let cy = recordSize / 2
                        let rad = atan2(Double(val.location.y - cy), Double(val.location.x - cx))
                        if let prev = lastTouchRad {
                            var diff = rad - prev
                            if diff > .pi { diff -= 2 * .pi }
                            if diff < -.pi { diff += 2 * .pi }
                            let deg = diff * 180.0 / .pi
                            angle += deg
                            deck.updateScratch(deltaSeconds: (diff / (2 * .pi)) * 1.8)
                        }
                        lastTouchRad = rad
                    }
                    .onEnded { _ in
                        lastTouchRad = nil
                        if isScratchGestureActive {
                            isScratchGestureActive = false
                            deck.endScratch()
                        }
                    }
            )
            .onTapGesture {
                if deck.track == nil { onEmptyTap() } else { deck.togglePlay() }
            }

            // Static CDJ-3000 Center Micro-HUD (does NOT spin — stays razor-readable!)
            if deck.track != nil {
                VStack(spacing: 0) {
                    Text(String(format: "%.1f", deck.effectiveBPM))
                        .font(.system(size: max(8.5, size * 0.075), weight: .black))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text(formatRemain(deck.remainingTime))
                        .font(.system(size: max(7.5, size * 0.062), weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(deck.isNearEnd ? .red : accent)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.72))
                .clipShape(Capsule())
                .allowsHitTesting(false)
            }

            // Live Scratch / Backspin Badge
            if isScratchGestureActive || deck.isBackspinning {
                Text(deck.isBackspinning ? "BACKSPIN" : "SCRATCH")
                    .font(.system(size: 8.5, weight: .black))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.black.opacity(0.86))
                    .foregroundColor(deck.isBackspinning ? Color(red: 168/255, green: 85/255, blue: 247/255) : accent)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(accent.opacity(0.8), lineWidth: 0.8))
                    .offset(y: -size * 0.42)
                    .allowsHitTesting(false)
            }

            // Turntable Tonearm
            VStack(spacing: 0) {
                Circle().fill(Color(white: 0.48)).frame(width: 10, height: 10).overlay(Circle().stroke(.black, lineWidth: 1.5))
                Rectangle().fill(Color(white: 0.68)).frame(width: 2.2, height: size * 0.39)
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 5.5, height: 9)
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

// MARK: - 6. Live DJ Set Recordings Manager Sheet (With iOS Share Sheet Export!)

struct MixRecordingsSheet: View {
    @ObservedObject var mixer: KongMixController
    @Environment(\.dismiss) private var dismiss
    @State private var shareURL: URL? = nil

    private let bgDark = Color(red: 11/255, green: 12/255, blue: 16/255)
    private let bgCard = Color(red: 22/255, green: 24/255, blue: 31/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let crimsonB = Color(red: 255/255, green: 45/255, blue: 85/255)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("บันทึกมิกซ์สด (Recorded Sets)", systemImage: "waveform.circle.fill")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(crimsonB)
                Spacer()
                Button("ปิด") {
                    mixer.stopPreviewRecording()
                    dismiss()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.gray)
            }
            .padding(14)

            if mixer.recordings.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "record.circle")
                        .font(.system(size: 36))
                        .foregroundColor(crimsonB.opacity(0.6))
                    Text("ยังไม่มีไฟล์บันทึกมิกซ์")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text("กดปุ่ม REC สีแดงด้านบนระหว่างมิกซ์เพื่อบันทึกเสียงสดทั้ง 2 Deck + Stems + FX + สแครชแผ่น")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(mixer.recordings) { item in
                            let playing = (mixer.playingRecordingId == item.id)
                            HStack(spacing: 10) {
                                Button {
                                    mixer.togglePreviewRecording(item)
                                } label: {
                                    Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 28))
                                        .foregroundColor(playing ? crimsonB : cyanA)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(item.formattedSize)
                                        .font(.system(size: 11))
                                        .foregroundColor(.gray)
                                }

                                Spacer()

                                Button {
                                    shareURL = item.url
                                } label: {
                                    Label("แชร์", systemImage: "square.and.arrow.up")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(cyanA.opacity(0.2))
                                        .foregroundColor(cyanA)
                                        .clipShape(Capsule())
                                }

                                Button {
                                    mixer.deleteRecording(item)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundColor(.gray)
                                        .padding(6)
                                }
                            }
                            .padding(10)
                            .background(bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(bgDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { mixer.refreshRecordings() }
        .onDisappear { mixer.stopPreviewRecording() }
        .sheet(item: Binding(
            get: { shareURL.map { ShareURLWrapper(url: $0) } },
            set: { if $0 == nil { shareURL = nil } }
        )) { wrapper in
            MixActivityShareSheet(url: wrapper.url)
        }
    }
}

private struct ShareURLWrapper: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct MixActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
