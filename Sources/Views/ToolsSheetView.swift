import SwiftUI

struct ToolsSheetView: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var settings: AppSettings
    let onStartBlackout: () -> Void
    @Environment(\.dismiss) private var dismiss

    @StateObject private var updater = AppUpdater()
    @State private var copiedSource = false

    private let bgDark = Color(red: 13/255, green: 17/255, blue: 23/255)
    private let bgCard = Color(red: 20/255, green: 25/255, blue: 34/255)
    private let bgBtn = Color(red: 30/255, green: 36/255, blue: 48/255)
    private let border = Color(red: 38/255, green: 46/255, blue: 58/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)

    private let speedPresets: [(label: String, value: Double)] = [
        ("0.75x", 0.75),
        ("0.85x", 0.85),
        ("1.0x", 1.0),
        ("1.25x", 1.25),
        ("1.5x", 1.5),
        ("1.75x", 1.75),
        ("2.0x", 2.0)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Quick Action Cards: Blackout / PiP / Clean Cache
                    HStack(spacing: 10) {
                        actionCard(
                            title: "จอดำ OLED",
                            subtitle: "ประหยัดแบตสุด",
                            icon: "moon.fill",
                            bg: Color.black,
                            fg: emeraldFg
                        ) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                onStartBlackout()
                            }
                        }

                        actionCard(
                            title: "จอลอย PiP",
                            subtitle: "ดู MV มุมจอ",
                            icon: "pip.enter",
                            bg: blueBg,
                            fg: blueFg
                        ) {
                            browser.togglePiP()
                            dismiss()
                        }

                        actionCard(
                            title: "ล้างแคช",
                            subtitle: "คืน RAM ทันที",
                            icon: "sparkles",
                            bg: amberBg,
                            fg: amberFg
                        ) {
                            browser.cleanCache()
                            dismiss()
                        }
                    }

                    // Sleep Timer section
                    sectionCard(title: "ตั้งเวลาปิดเพลงอัตโนมัติ (Sleep Timer)", badge: browser.sleepTimerBadge) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            timerBtn("ปิด", active: browser.sleepTimerBadge == nil) {
                                browser.cancelSleepTimer()
                            }
                            timerBtn("จบเพลงนี้", active: browser.sleepAtEndOfTrack) {
                                browser.setSleepAtEndOfTrack()
                            }
                            timerBtn("15 นาที", active: false) { browser.setSleepTimer(minutes: 15) }
                            timerBtn("30 นาที", active: false) { browser.setSleepTimer(minutes: 30) }
                            timerBtn("45 นาที", active: false) { browser.setSleepTimer(minutes: 45) }
                            timerBtn("60 นาที", active: false) { browser.setSleepTimer(minutes: 60) }
                        }
                    }

                    // Playback Speed section
                    sectionCard(
                        title: "ความเร็วเพลง (Slowed / Nightcore)",
                        badge: String(format: "%.2fx", settings.playbackSpeed)
                    ) {
                        VStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { settings.playbackSpeed },
                                    set: { browser.setPlaybackSpeed($0) }
                                ),
                                in: 0.5...2.0,
                                step: 0.05
                            )
                            .tint(emeraldFg)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(speedPresets, id: \.value) { item in
                                        let active = abs(settings.playbackSpeed - item.value) < 0.01
                                        Button {
                                            browser.setPlaybackSpeed(item.value)
                                        } label: {
                                            Text(item.label)
                                                .font(.system(size: 12, weight: .semibold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(active ? emeraldBg : bgBtn)
                                                .foregroundColor(active ? emeraldFg : .white)
                                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? emeraldFg.opacity(0.6) : border, lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Browser User-Agent Mode section
                    sectionCard(title: "โหมดหน้าเว็บ (Mobile / Desktop)", badge: settings.userAgentMode.uppercased()) {
                        HStack(spacing: 8) {
                            uaModeBtn("Auto", subtitle: "แนะนำ", mode: "auto")
                            uaModeBtn("Desktop", subtitle: "ไม่เด้งไปแอป", mode: "desktop")
                            uaModeBtn("Mobile", subtitle: "พอดีจอมือถือ", mode: "mobile")
                        }
                    }

                    // In-App GitHub Updater + SideStore/AltStore Source
                    sectionCard(title: "อัปเดตแอปจาก GitHub", badge: "v\(updater.currentVersion)") {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                Task { await updater.checkForUpdates() }
                            } label: {
                                HStack {
                                    if updater.isChecking {
                                        ProgressView().tint(emeraldFg)
                                        Text("กำลังตรวจสอบเวอร์ชันล่าสุด...")
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                        Text("ตรวจสอบอัปเดตล่าสุดจาก GitHub")
                                    }
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(blueBg)
                                .foregroundColor(blueFg)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(blueFg.opacity(0.5), lineWidth: 1))
                            }
                            .disabled(updater.isChecking)

                            if let err = updater.errorMessage {
                                Text(err)
                                    .font(.system(size: 11))
                                    .foregroundColor(amberFg)
                            }

                            if let info = updater.updateInfo {
                                if info.isUpdateAvailable {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text("พบเวอร์ชันใหม่ v\(info.latestVersion) (ปัจจุบัน v\(info.currentVersion))")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(emeraldFg)

                                        HStack(spacing: 6) {
                                            Button {
                                                updater.openInSideStore(ipaUrl: info.ipaDownloadUrl)
                                            } label: {
                                                Text("SideStore")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .frame(maxWidth: .infinity)
                                                    .padding(.vertical, 8)
                                                    .background(emeraldBg)
                                                    .foregroundColor(emeraldFg)
                                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                            }

                                            Button {
                                                updater.openInAltStore(ipaUrl: info.ipaDownloadUrl)
                                            } label: {
                                                Text("AltStore")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .frame(maxWidth: .infinity)
                                                    .padding(.vertical, 8)
                                                    .background(blueBg)
                                                    .foregroundColor(blueFg)
                                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                            }

                                            Button {
                                                updater.openDirectDownload(ipaUrl: info.ipaDownloadUrl)
                                            } label: {
                                                Text("โหลด .ipa")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .frame(maxWidth: .infinity)
                                                    .padding(.vertical, 8)
                                                    .background(bgBtn)
                                                    .foregroundColor(.white)
                                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                            }
                                        }
                                    }
                                    .padding(10)
                                    .background(bgDark)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(emeraldFg.opacity(0.4), lineWidth: 1))
                                } else {
                                    Text("คุณใช้เวอร์ชันล่าสุดแล้ว (v\(info.latestVersion))")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(emeraldFg)
                                }
                            }

                            Button {
                                UIPasteboard.general.string = AppUpdater.sideStoreSourceUrl
                                copiedSource = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    copiedSource = false
                                }
                            } label: {
                                Label(
                                    copiedSource ? "คัดลอกลิงก์ Source แล้ว!" : "คัดลอกลิงก์ Source สำหรับ SideStore / AltStore",
                                    systemImage: copiedSource ? "checkmark.circle.fill" : "doc.on.doc"
                                )
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(bgBtn)
                                .foregroundColor(copiedSource ? emeraldFg : .gray)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("เครื่องมือ KONG_TUBE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("ปิด") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func actionCard(title: String, subtitle: String, icon: String, bg: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(fg)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.gray)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: 1))
        }
    }

    private func sectionCard<Content: View>(title: String, badge: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(emeraldBg)
                        .foregroundColor(emeraldFg)
                        .clipShape(Capsule())
                }
            }
            content()
        }
        .padding(12)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: 1))
    }

    private func timerBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? emeraldBg : bgBtn)
                .foregroundColor(active ? emeraldFg : .white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? emeraldFg.opacity(0.6) : border, lineWidth: 1))
        }
    }

    private func uaModeBtn(_ title: String, subtitle: String, mode: String) -> some View {
        let active = settings.userAgentMode == mode
        return Button {
            browser.setUserAgentMode(mode)
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(active ? blueFg : .white)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.gray)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? blueBg : bgBtn)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? blueFg.opacity(0.6) : border, lineWidth: 1))
        }
    }
}
