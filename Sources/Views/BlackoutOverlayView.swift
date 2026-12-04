import SwiftUI
import UIKit

struct BlackoutOverlayView: View {
    @ObservedObject var player: NativePlayerController
    let onExit: () -> Void

    @State private var savedBrightness: CGFloat = 0.5
    @State private var isDimmed = false
    @State private var isPressingUnlock = false

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
    private let dimText = Color.white.opacity(0.45)
    private let dimBorder = Color.white.opacity(0.18)

    private var activeScreen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)?.screen
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                // Zero-churn minute-synced dim clock (no recreated Timer on playback ticks!)
                TimelineView(.everyMinute) { context in
                    Text(timeString(context.date))
                        .font(.system(size: 52, weight: .thin, design: .rounded))
                        .foregroundColor(Color.white.opacity(0.32))
                        .monospacedDigit()
                }

                // Now playing title + sleep timer badge
                VStack(spacing: 8) {
                    Text(player.nowPlayingTitle)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 28)

                    if let badge = player.sleepTimerBadge {
                        Label("ปิดอัตโนมัติ: \(badge)", systemImage: "moon.zzz.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(red: 74/255, green: 222/255, blue: 128/255).opacity(0.7))
                    }
                }

                // Large pocket-friendly media controls
                HStack(spacing: 32) {
                    Button {
                        player.playPrevious()
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 26))
                            .frame(width: 64, height: 64)
                            .foregroundColor(dimText)
                            .background(Color.white.opacity(0.05))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(dimBorder, lineWidth: 1))
                    }
                    .accessibilityLabel("เพลงก่อนหน้า")

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32))
                            .frame(width: 82, height: 82)
                            .foregroundColor(Color(red: 249/255, green: 36/255, blue: 60/255).opacity(0.9))
                            .background(Color(red: 56/255, green: 20/255, blue: 25/255).opacity(0.55))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color(red: 249/255, green: 36/255, blue: 60/255).opacity(0.5), lineWidth: 1.5))
                    }
                    .accessibilityLabel(player.isPlaying ? "หยุดชั่วคราว" : "เล่น")

                    Button {
                        player.playNext()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 26))
                            .frame(width: 64, height: 64)
                            .foregroundColor(dimText)
                            .background(Color.white.opacity(0.05))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(dimBorder, lineWidth: 1))
                    }
                    .accessibilityLabel("เพลงถัดไป")
                }

                Spacer()

                // Long-press to unlock (prevents accidental touches in pocket)
                VStack(spacing: 6) {
                    Label(isPressingUnlock ? "กำลังปลดล็อก..." : "กดค้างเพื่อออกจากโหมดจอดำ", systemImage: "lock.open.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(isPressingUnlock ? .white : dimText)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(isPressingUnlock ? Color.white.opacity(0.18) : Color.white.opacity(0.05))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(dimBorder, lineWidth: 1))
                        .onLongPressGesture(minimumDuration: 0.7, perform: {
                            onExit()
                        }, onPressingChanged: { pressing in
                            isPressingUnlock = pressing
                        })

                    Text("OLED Blackout Mode • ประหยัดแบตสูงสุด")
                        .font(.system(size: 11))
                        .foregroundColor(Color.white.opacity(0.22))
                }
                .padding(.bottom, 32)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            applyDimIfNeeded()
        }
        .onDisappear {
            restoreBrightnessIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            restoreBrightnessIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            applyDimIfNeeded()
        }
    }

    private func applyDimIfNeeded() {
        guard !isDimmed, let screen = activeScreen else { return }
        savedBrightness = screen.brightness
        screen.brightness = min(savedBrightness, 0.08)
        isDimmed = true
    }

    private func restoreBrightnessIfNeeded() {
        guard isDimmed, let screen = activeScreen else { return }
        screen.brightness = savedBrightness
        isDimmed = false
    }

    private func timeString(_ date: Date) -> String {
        Self.timeFormatter.string(from: date)
    }
}
