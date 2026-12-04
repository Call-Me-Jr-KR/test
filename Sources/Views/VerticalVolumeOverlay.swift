import SwiftUI

struct VerticalVolumeOverlay: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var settings: AppSettings
    let onDismiss: () -> Void

    private let trackHeight: CGFloat = 170
    private let bgPopup = Color(red: 28/255, green: 28/255, blue: 30/255)
    private let bgBtn = Color(red: 44/255, green: 44/255, blue: 46/255)
    private let border = Color(red: 58/255, green: 58/255, blue: 62/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let redBg = Color(red: 100/255, green: 24/255, blue: 28/255)
    private let redFg = Color(red: 255/255, green: 120/255, blue: 128/255)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 8) {
                Text(settings.isMuted ? "MUTE" : "\(settings.musicVolume)%")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(settings.isMuted ? redFg : crimson)
                    .monospacedDigit()

                Button {
                    player.setVolumeExact(settings.musicVolume + 1)
                } label: {
                    Text("+")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(bgBtn)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .disabled(settings.musicVolume >= 100)
                .opacity(settings.musicVolume >= 100 ? 0.45 : 1)

                GeometryReader { geo in
                    let h = geo.size.height
                    let pad: CGFloat = 12
                    let usable = max(1, h - pad * 2)
                    let ratio = CGFloat(settings.musicVolume) / 100.0
                    let thumbY = (h - pad) - ratio * usable

                    ZStack {
                        ForEach([0, 25, 50, 75, 100], id: \.self) { tick in
                            let ty = (h - pad) - (CGFloat(tick) / 100.0) * usable
                            HStack(spacing: 16) {
                                Rectangle().fill(border).frame(width: 6, height: 1)
                                Rectangle().fill(border).frame(width: 6, height: 1)
                            }
                            .position(x: geo.size.width / 2, y: ty)
                        }

                        Capsule()
                            .fill(Color(red: 15/255, green: 15/255, blue: 15/255))
                            .overlay(Capsule().stroke(border, lineWidth: 1))
                            .frame(width: 8, height: usable)
                            .position(x: geo.size.width / 2, y: h / 2)

                        let fillH = max(0, (h - pad) - thumbY)
                        if fillH > 0 {
                            Capsule()
                                .fill(settings.isMuted ? Color.gray : crimson)
                                .frame(width: 8, height: fillH)
                                .position(x: geo.size.width / 2, y: (h - pad) - fillH / 2)
                        }

                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(settings.isMuted ? redFg : crimson, lineWidth: 2.5))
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
                                if pct != settings.musicVolume || (settings.isMuted && pct > 0) {
                                    player.setVolumeExact(pct)
                                }
                            }
                    )
                }
                .frame(height: trackHeight)

                Button {
                    player.setVolumeExact(settings.musicVolume - 1)
                } label: {
                    Text("−")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(bgBtn)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .disabled(settings.musicVolume <= 0)
                .opacity(settings.musicVolume <= 0 ? 0.45 : 1)

                Button {
                    player.toggleMute()
                } label: {
                    Text(settings.isMuted ? "Unmute" : "Mute")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(settings.isMuted ? redBg : bgBtn)
                        .foregroundColor(settings.isMuted ? redFg : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(10)
            .frame(width: 84)
            .background(bgPopup)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1))
            .shadow(color: .black.opacity(0.65), radius: 18, y: 8)
            .padding(.trailing, 12)
            .padding(.top, 56)
        }
    }
}
