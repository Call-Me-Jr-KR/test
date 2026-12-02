import SwiftUI

struct VerticalVolumeOverlay: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var settings: AppSettings
    let onDismiss: () -> Void

    private let trackHeight: CGFloat = 170
    private let bgPopup = Color(red: 20/255, green: 25/255, blue: 34/255)
    private let bgBtn = Color(red: 30/255, green: 36/255, blue: 48/255)
    private let border = Color(red: 52/255, green: 62/255, blue: 78/255)
    private let emerald = Color(red: 63/255, green: 185/255, blue: 80/255)
    private let emeraldLight = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let redBg = Color(red: 64/255, green: 24/255, blue: 28/255)
    private let redFg = Color(red: 248/255, green: 113/255, blue: 113/255)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 8) {
                Text(settings.isMuted ? "MUTE" : "\(settings.musicVolume)%")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(settings.isMuted ? redFg : emeraldLight)
                    .monospacedDigit()

                Button {
                    browser.setVolumeExact(settings.musicVolume + 1)
                } label: {
                    Text("+")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(bgBtn)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
                }

                // Vertical 1% precision drag track
                GeometryReader { geo in
                    let h = geo.size.height
                    let pad: CGFloat = 12
                    let usable = max(1, h - pad * 2)
                    let ratio = CGFloat(settings.musicVolume) / 100.0
                    let thumbY = (h - pad) - ratio * usable

                    ZStack {
                        // Tick marks (0%, 25%, 50%, 75%, 100%)
                        ForEach([0, 25, 50, 75, 100], id: \.self) { tick in
                            let ty = (h - pad) - (CGFloat(tick) / 100.0) * usable
                            HStack(spacing: 16) {
                                Rectangle().fill(border).frame(width: 6, height: 1)
                                Rectangle().fill(border).frame(width: 6, height: 1)
                            }
                            .position(x: geo.size.width / 2, y: ty)
                        }

                        // Dark rail
                        Capsule()
                            .fill(Color(red: 11/255, green: 14/255, blue: 20/255))
                            .overlay(Capsule().stroke(border, lineWidth: 1))
                            .frame(width: 8, height: usable)
                            .position(x: geo.size.width / 2, y: h / 2)

                        // Emerald filled bar
                        let fillH = max(0, (h - pad) - thumbY)
                        if fillH > 0 {
                            Capsule()
                                .fill(settings.isMuted ? Color.gray : emerald)
                                .frame(width: 8, height: fillH)
                                .position(x: geo.size.width / 2, y: (h - pad) - fillH / 2)
                        }

                        // Glowing thumb handle
                        Circle()
                            .fill(Color(red: 230/255, green: 237/255, blue: 243/255))
                            .overlay(Circle().stroke(settings.isMuted ? redFg : emeraldLight, lineWidth: 2.5))
                            .frame(width: 20, height: 20)
                            .position(x: geo.size.width / 2, y: thumbY)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clampedY = max(pad, min(h - pad, value.location.y))
                                let newRatio = 1.0 - ((clampedY - pad) / usable)
                                let pct = Int((newRatio * 100.0).rounded())
                                if pct != settings.musicVolume || settings.isMuted {
                                    browser.setVolumeExact(pct)
                                }
                            }
                    )
                }
                .frame(height: trackHeight)

                Button {
                    browser.setVolumeExact(settings.musicVolume - 1)
                } label: {
                    Text("−")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(bgBtn)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
                }

                Button {
                    browser.toggleMute()
                } label: {
                    Text(settings.isMuted ? "Unmute" : "Mute")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(settings.isMuted ? redBg : bgBtn)
                        .foregroundColor(settings.isMuted ? redFg : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(settings.isMuted ? Color(red: 140/255, green: 48/255, blue: 56/255) : border, lineWidth: 1)
                        )
                }
            }
            .padding(10)
            .frame(width: 84)
            .background(bgPopup)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
            .padding(.trailing, 12)
            .padding(.bottom, 64)
        }
    }
}
