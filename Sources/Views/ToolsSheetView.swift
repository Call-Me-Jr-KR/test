import SwiftUI

struct ToolsSheetView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var settings: AppSettings
    @ObservedObject var otaManager: OTAManager
    @ObservedObject var leakStore: UnblockedAdStore
    @ObservedObject var downloadManager: DownloadManager
    @ObservedObject var updater: AppUpdater
    let onStartBlackout: () -> Void
    var onOpenShield: (() -> Void)? = nil
    var onOpenDownloads: (() -> Void)? = nil
    var onOpenBrowser: (() -> Void)? = nil

    @State private var copiedSource = false
    @State private var copyResetTask: Task<Void, Never>? = nil

    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 24/255)
    private let bgBtn = Color(red: 39/255, green: 39/255, blue: 39/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 46/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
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
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text("ตั้งค่า & เครื่องมือ KONG_TUBE")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(.top, 4)

                // Futuristic KONG SHIELD Hero Entry Card
                Button {
                    onOpenShield?()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill((settings.adBlockEnabled ? emeraldFg : Color.gray).opacity(0.18))
                                .frame(width: 46, height: 46)
                            Image(systemName: settings.adBlockEnabled ? "shield.lefthalf.filled" : "shield.slash.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(settings.adBlockEnabled ? (settings.shieldLevel == "nuclear" ? crimson : emeraldFg) : .gray)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("KONG SHIELD")
                                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                                    .foregroundColor(.white)
                                Text(settings.adBlockEnabled ? settings.shieldLevel.uppercased() : "OFF")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(settings.adBlockEnabled ? emeraldBg : bgBtn)
                                    .foregroundColor(settings.adBlockEnabled ? emeraldFg : .gray)
                                    .clipShape(Capsule())
                            }
                            Text("บล็อก 5 ชั้น: \(settings.lifetimeBlockedCount) ครั้ง • โฆษณาหลุด: \(leakStore.activeLeakCount)")
                                .font(.system(size: 11))
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.gray)
                    }
                    .padding(12)
                    .background(
                        LinearGradient(
                            colors: [bgCard, settings.adBlockEnabled ? emeraldBg.opacity(0.45) : bgCard],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(settings.adBlockEnabled ? emeraldFg.opacity(0.4) : border, lineWidth: 1)
                    )
                }

                // Downloads & Web Video Browser Quick Entry Cards
                HStack(spacing: 10) {
                    Button {
                        onOpenDownloads?()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(crimson)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ไฟล์ที่ดาวน์โหลด")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Text(downloadManager.activeDownloads.isEmpty
                                     ? "\(downloadManager.downloadedItems.count) ไฟล์ (M4A/MP3/MP4)"
                                     : "กำลังโหลด \(downloadManager.activeDownloads.count) ไฟล์...")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(downloadManager.activeDownloads.isEmpty ? .gray : emeraldFg)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(crimson.opacity(0.35), lineWidth: 1))
                    }

                    Button {
                        onOpenBrowser?()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "safari.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(blueFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("เว็บเบราว์เซอร์")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Text("เปิดเว็บ & โหลดวิดีโอ")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.gray)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(blueFg.opacity(0.35), lineWidth: 1))
                    }
                }

                // Quick Action Cards: OLED Blackout / Fullscreen Video / PiP / Clean Cache
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    actionCard(title: "จอดำ OLED", icon: "moon.fill", bg: Color.black, fg: emeraldFg) {
                        onStartBlackout()
                    }
                    actionCard(title: "เต็มจอ HD", icon: "arrow.up.left.and.arrow.down.right", bg: crimsonBg, fg: crimson) {
                        player.enterFullscreenVideo()
                    }
                    .opacity(player.canUseVideoPresentation ? 1 : 0.45)

                    actionCard(title: "จอลอย PiP", icon: "pip.enter", bg: blueBg, fg: blueFg) {
                        player.togglePiP()
                    }
                    .opacity(player.canUseVideoPresentation ? 1 : 0.45)
                    actionCard(title: "ล้างแคช", icon: "sparkles", bg: amberBg, fg: amberFg) {
                        player.cleanCache()
                    }
                }

                // CarPlay Integration Status Card
                sectionCard(
                    title: "Apple CarPlay & พวงมาลัยรถยนต์",
                    badge: player.isCarPlayAudioConnected ? "เชื่อมต่อแล้ว" : "พร้อมใช้งาน"
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "car.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(player.isCarPlayAudioConnected ? emeraldFg : blueFg)
                            Text(player.isCarPlayAudioConnected
                                 ? "กำลังเชื่อมต่อเสียงผ่าน Apple CarPlay (เปิด LockCtrl อัตโนมัติ)"
                                 : "รองรับ CarPlay Now Playing + ปุ่มพวงมาลัย (Play/Pause/Next/Prev/Shuffle/Repeat/Like)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        Text("• หน้าแอป CarPlay เต็มรูปแบบ (4 แท็บ: ล่าสุด / เพลย์ลิสต์ / ออฟไลน์ / วิทยุ) พร้อมทำงานทันทีเมื่อเซ็นด้วยสิทธิ์ CarPlay (Paid Apple Dev / TrollStore) — ส่วนเครื่องที่ลงผ่าน Sideloadly / SideStore ฟรีจะคุมได้เต็มรูปแบบผ่านหน้า \"กำลังเล่น (Now Playing)\" และกล่องเพลงข้างแผนที่บนจอ CarPlay")
                            .font(.system(size: 10.5))
                            .foregroundColor(.gray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Playback & Gaming Modes
                sectionCard(title: "โหมดการเล่น & ประหยัดแบต", badge: settings.audioOnlyEco ? "AUDIO" : "VIDEO HD") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        modeToggleBtn(
                            title: settings.audioOnlyEco ? "🎧 Audio-Only (เปิด)" : "📺 ดูวิดีโอ HD (เปิด)",
                            active: true,
                            bg: settings.audioOnlyEco ? emeraldBg : crimsonBg,
                            fg: settings.audioOnlyEco ? emeraldFg : crimson
                        ) { player.toggleAudioOnly() }

                        modeToggleBtn(
                            title: settings.adBlockEnabled ? "● Shield (เปิด)" : "○ Shield (ปิด)",
                            active: settings.adBlockEnabled,
                            bg: emeraldBg, fg: emeraldFg
                        ) { player.toggleAdBlock() }

                        modeToggleBtn(
                            title: settings.mixWithGames ? "● GameMix (เล่นพร้อมเกม)" : "○ LockCtrl (คุมหน้าจอล็อก)",
                            active: settings.mixWithGames,
                            bg: blueBg, fg: blueFg
                        ) { player.toggleMixWithGames() }

                        modeToggleBtn(
                            title: settings.hideYouTubeShorts ? "● ซ่อน Shorts" : "○ แสดงคลิปสั้นปกติ",
                            active: settings.hideYouTubeShorts,
                            bg: amberBg, fg: amberFg
                        ) { player.toggleHideShorts() }
                    }
                }

                // Sleep Timer
                sectionCard(title: "ตั้งเวลาปิดเพลงอัตโนมัติ (Sleep Timer)", badge: player.sleepTimerBadge) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        timerBtn("ปิด", active: player.sleepTimerBadge == nil) { player.cancelSleepTimer() }
                        timerBtn("จบเพลงนี้", active: player.sleepAtEndOfTrack) { player.setSleepAtEndOfTrack() }
                        timerBtn("15 นาที", active: player.sleepSelectedMinutes == 15) { player.setSleepTimer(minutes: 15) }
                        timerBtn("30 นาที", active: player.sleepSelectedMinutes == 30) { player.setSleepTimer(minutes: 30) }
                        timerBtn("45 นาที", active: player.sleepSelectedMinutes == 45) { player.setSleepTimer(minutes: 45) }
                        timerBtn("60 นาที", active: player.sleepSelectedMinutes == 60) { player.setSleepTimer(minutes: 60) }
                    }
                }

                // Playback Speed
                sectionCard(
                    title: "ความเร็วเพลง / วิดีโอ (Slowed / Nightcore)",
                    badge: String(format: "%.2fx", settings.playbackSpeed)
                ) {
                    VStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { settings.playbackSpeed },
                                set: { player.setPlaybackSpeed($0) }
                            ),
                            in: 0.5...2.0,
                            step: 0.05
                        )
                        .tint(crimson)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(speedPresets, id: \.value) { item in
                                    let active = abs(settings.playbackSpeed - item.value) < 0.01
                                    Button {
                                        player.setPlaybackSpeed(item.value)
                                    } label: {
                                        Text(item.label)
                                            .font(.system(size: 12, weight: .semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(active ? crimson : bgBtn)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }
                }

                // Browser Fallback Mode (Mobile / Desktop)
                sectionCard(title: "โหมดหน้าเว็บสำรอง (Web Fallback UA)", badge: settings.userAgentMode.uppercased()) {
                    HStack(spacing: 8) {
                        uaModeBtn("Auto", subtitle: "แนะนำ", mode: "auto")
                        uaModeBtn("Desktop", subtitle: "ไม่เด้งไปแอป", mode: "desktop")
                        uaModeBtn("Mobile", subtitle: "พอดีจอมือถือ", mode: "mobile")
                    }
                }

                // In-App Live OTA Hot-Update (No .ipa needed) + GitHub Release Updater
                sectionCard(title: "อัปเดต KONG_TUBE จาก GitHub", badge: "v\(updater.currentVersion) • OTA \(otaManager.installedVersion)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            Task { await player.syncOTAAndReload() }
                        } label: {
                            HStack {
                                if otaManager.isUpdating {
                                    ProgressView().tint(emeraldFg)
                                    Text("กำลังดึง OTA Pack จาก GitHub...")
                                } else {
                                    Image(systemName: "bolt.horizontal.circle.fill")
                                    Text("อัปเดตสดในแอป (OTA — ไม่ต้องลง .ipa)")
                                }
                            }
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(emeraldBg)
                            .foregroundColor(emeraldFg)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(emeraldFg.opacity(0.5), lineWidth: 1))
                        }
                        .disabled(otaManager.isUpdating)

                        if let otaMsg = otaManager.statusMessage {
                            Text(otaMsg)
                                .font(.system(size: 11))
                                .foregroundColor(emeraldFg)
                        }

                        Button {
                            Task { await updater.checkForUpdates() }
                        } label: {
                            HStack {
                                if updater.isChecking {
                                    ProgressView().tint(.white)
                                    Text("กำลังตรวจสอบเวอร์ชัน .ipa ล่าสุด...")
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    Text("เช็คเวอร์ชัน .ipa เต็ม (GitHub Release)")
                                }
                            }
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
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
                                        Button { updater.openInSideStore(ipaUrl: info.ipaDownloadUrl) } label: {
                                            Text("SideStore")
                                                .font(.system(size: 12, weight: .semibold))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(emeraldBg)
                                                .foregroundColor(emeraldFg)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        Button { updater.openInAltStore(ipaUrl: info.ipaDownloadUrl) } label: {
                                            Text("AltStore")
                                                .font(.system(size: 12, weight: .semibold))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(blueBg)
                                                .foregroundColor(blueFg)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        Button { updater.openDirectDownload(ipaUrl: info.ipaDownloadUrl) } label: {
                                            Text("โหลด .ipa")
                                                .font(.system(size: 12, weight: .semibold))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(bgBtn)
                                                .foregroundColor(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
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
                            copyResetTask?.cancel()
                            copyResetTask = Task {
                                try? await Task.sleep(nanoseconds: 2_000_000_000)
                                guard !Task.isCancelled else { return }
                                copiedSource = false
                            }
                        } label: {
                            Label(
                                copiedSource ? "คัดลอกลิงก์ Source แล้ว!" : "คัดลอกลิงก์ Source (SideStore / AltStore)",
                                systemImage: copiedSource ? "checkmark.circle.fill" : "doc.on.doc"
                            )
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(bgBtn)
                            .foregroundColor(copiedSource ? emeraldFg : .white.opacity(0.8))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(bgDark)
    }

    private func actionCard(title: String, icon: String, bg: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(fg)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
        }
    }

    private func modeToggleBtn(title: String, active: Bool, bg: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 9)
                .background(active ? bg : bgBtn)
                .foregroundColor(active ? fg : .gray)
                .clipShape(RoundedRectangle(cornerRadius: 9))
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
                        .background(crimsonBg)
                        .foregroundColor(crimson)
                        .clipShape(Capsule())
                }
            }
            content()
        }
        .padding(12)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func timerBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? crimson : bgBtn)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func uaModeBtn(_ title: String, subtitle: String, mode: String) -> some View {
        let active = settings.userAgentMode == mode
        return Button {
            player.setUserAgentMode(mode)
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(active ? .white.opacity(0.85) : .gray)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? crimson : bgBtn)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
    }
}
