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
    var onOpenYouTubeLogin: (() -> Void)? = nil

    @State private var showSpeedControls = false
    @State private var showAdvancedSection = false
    @State private var hasSignedInWebSession = false
    @State private var copiedSource = false
    @State private var copyResetTask: Task<Void, Never>? = nil

    private var bgDark: Color {
        settings.oledPureBlackEnabled
            ? Color.black
            : Color(red: 15/255, green: 15/255, blue: 15/255)
    }
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 26/255)
    private let bgBtn = Color(red: 39/255, green: 39/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 50/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    private let speedPresets: [(label: String, value: Double)] = [
        ("0.75x", 0.75),
        ("1.0x", 1.0),
        ("1.25x", 1.25),
        ("1.5x", 1.5),
        ("1.75x", 1.75),
        ("2.0x", 2.0)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("ตั้งค่า")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.top, 4)

                // MARK: 1. Playback & Comfort (Everyday controls)
                settingsGroup(title: "การฟังเพลงและวิดีโอ") {
                    // Audio-only toggle
                    settingsToggleRow(
                        icon: settings.audioOnlyEco ? "headphones" : "play.tv.fill",
                        iconColor: settings.audioOnlyEco ? emeraldFg : crimson,
                        title: "ฟังเฉพาะเสียง (ประหยัดแบต)",
                        subtitle: settings.audioOnlyEco ? "ปิดภาพวิดีโอ ประหยัดแบตและเน็ตสูงสุด" : "กำลังแสดงภาพวิดีโอระดับ HD",
                        isOn: Binding(
                            get: { settings.audioOnlyEco },
                            set: { newVal in
                                if newVal != settings.audioOnlyEco {
                                    player.toggleAudioOnly()
                                }
                            }
                        )
                    )

                    dividerLine

                    // Sleep Timer
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            iconBadge("timer", color: amberFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ตั้งเวลาปิดเพลงอัตโนมัติ")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(player.sleepTimerBadge == nil ? "ปิดอยู่" : "จะหยุดใน: \(player.sleepTimerBadge!)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(player.sleepTimerBadge == nil ? textMuted : crimson)
                            }
                            Spacer()
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                            timerBtn("ปิด", active: player.sleepTimerBadge == nil) { player.cancelSleepTimer() }
                            timerBtn("จบเพลงนี้", active: player.sleepAtEndOfTrack) { player.setSleepAtEndOfTrack() }
                            timerBtn("15 นาที", active: player.sleepSelectedMinutes == 15) { player.setSleepTimer(minutes: 15) }
                            timerBtn("30 นาที", active: player.sleepSelectedMinutes == 30) { player.setSleepTimer(minutes: 30) }
                            timerBtn("45 นาที", active: player.sleepSelectedMinutes == 45) { player.setSleepTimer(minutes: 45) }
                            timerBtn("60 นาที", active: player.sleepSelectedMinutes == 60) { player.setSleepTimer(minutes: 60) }
                        }
                    }
                    .padding(12)

                    dividerLine

                    // Playback Speed (collapsible row)
                    VStack(spacing: 10) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showSpeedControls.toggle()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                iconBadge("speedometer", color: blueFg)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("ความเร็วการเล่น")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text(abs(settings.playbackSpeed - 1.0) < 0.01 ? "ปกติ (1.0x)" : String(format: "%.2fx", settings.playbackSpeed))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(abs(settings.playbackSpeed - 1.0) < 0.01 ? textMuted : crimson)
                                }
                                Spacer()
                                Image(systemName: showSpeedControls ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(textMuted)
                            }
                        }

                        if showSpeedControls {
                            Slider(
                                value: Binding(
                                    get: { settings.playbackSpeed },
                                    set: { player.setPlaybackSpeed($0) }
                                ),
                                in: 0.5...2.0,
                                step: 0.05
                            )
                            .tint(crimson)

                            HStack(spacing: 6) {
                                ForEach(speedPresets, id: \.value) { item in
                                    let active = abs(settings.playbackSpeed - item.value) < 0.01
                                    Button {
                                        player.setPlaybackSpeed(item.value)
                                    } label: {
                                        Text(item.label)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(active ? crimson : bgBtn)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                            }

                            Toggle(isOn: Binding(
                                get: { settings.varispeedPitchEnabled },
                                set: { newVal in
                                    if newVal != settings.varispeedPitchEnabled {
                                        player.toggleVarispeedPitch()
                                    }
                                }
                            )) {
                                Text("โหมดเสียงเปลี่ยนตามสปีด (Slowed / Nightcore)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white.opacity(0.9))
                            }
                            .tint(crimson)
                        }
                    }
                    .padding(12)

                    dividerLine

                    settingsToggleRow(
                        icon: "clock.arrow.circlepath",
                        iconColor: blueFg,
                        title: "จำตำแหน่งที่ฟังค้างไว้",
                        subtitle: "เล่นต่อจากเวลาเดิมอัตโนมัติสำหรับคลิป/พอดแคสต์ยาว 5 นาทีขึ้นไป",
                        isOn: $settings.rememberPlaybackPosition
                    )

                    dividerLine

                    // OLED Blackout
                    Button {
                        onStartBlackout()
                    } label: {
                        HStack(spacing: 10) {
                            iconBadge("moon.fill", color: emeraldFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("โหมดพักจอดำ (OLED Blackout)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text("ปิดแสงหน้าจอขณะฟังเพลง กันมือลั่นและประหยัดแบต")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textMuted)
                        }
                        .padding(12)
                    }

                    // Show Fullscreen & PiP ONLY when a video is active (never show confusing disabled buttons)
                    if player.canUseVideoPresentation {
                        dividerLine
                        HStack(spacing: 8) {
                            Button {
                                player.enterFullscreenVideo()
                            } label: {
                                Label("เต็มจอ HD", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(crimsonBg)
                                    .foregroundColor(crimson)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                            Button {
                                player.togglePiP()
                            } label: {
                                Label("จอลอย PiP", systemImage: "pip.enter")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(blueBg)
                                    .foregroundColor(blueFg)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                        }
                        .padding(12)
                    }
                }

                // MARK: 2. Sound & Devices (Games & CarPlay)
                settingsGroup(title: "เสียงและการเชื่อมต่อ") {
                    settingsToggleRow(
                        icon: settings.mixWithGames ? "gamecontroller.fill" : "lock.fill",
                        iconColor: blueFg,
                        title: "เปิดเพลงคลอขณะเล่นเกม",
                        subtitle: settings.mixWithGames
                            ? "เปิดอยู่: ฟังเพลงพร้อมเสียงเกมได้ (ปรับเสียงเพลงแยก)"
                            : "ปิดอยู่: คุมเพลงผ่านหน้าจอล็อกและ CarPlay ได้เต็มรูปแบบ",
                        isOn: Binding(
                            get: { settings.mixWithGames },
                            set: { newVal in
                                if newVal != settings.mixWithGames {
                                    player.toggleMixWithGames()
                                }
                            }
                        )
                    )

                    dividerLine

                    HStack(spacing: 10) {
                        iconBadge("car.fill", color: player.isCarPlayAudioConnected ? emeraldFg : blueFg)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Apple CarPlay และบลูทูธ")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                if player.isCarPlayAudioConnected {
                                    Text("เชื่อมต่อแล้ว")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(emeraldBg)
                                        .foregroundColor(emeraldFg)
                                        .clipShape(Capsule())
                                }
                            }
                            Text("คุมเพลงผ่านหน้า \"กำลังเล่น (Now Playing)\" และปุ่มบลูทูธได้ทันที")
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)
                        }
                        Spacer()
                    }
                    .padding(12)
                }

                // MARK: 3. Ad Blocker & SponsorBlock (Simple Switches + Advanced Link)
                settingsGroup(title: "บล็อกโฆษณา & ข้ามช่วงนอกเรื่อง") {
                    settingsToggleRow(
                        icon: settings.adBlockEnabled ? "shield.lefthalf.filled" : "shield.slash.fill",
                        iconColor: settings.adBlockEnabled ? emeraldFg : textMuted,
                        title: "บล็อกโฆษณาอัตโนมัติ",
                        subtitle: "บล็อกไปแล้ว \(settings.lifetimeBlockedCount) ครั้ง",
                        isOn: Binding(
                            get: { settings.adBlockEnabled },
                            set: { newVal in
                                if newVal != settings.adBlockEnabled {
                                    player.toggleAdBlock()
                                }
                            }
                        )
                    )

                    dividerLine

                    settingsToggleRow(
                        icon: "forward.frame.fill",
                        iconColor: settings.sponsorBlockEnabled ? amberFg : textMuted,
                        title: "ข้ามช่วงสปอนเซอร์ในคลิป (SponsorBlock)",
                        subtitle: "ข้ามช่วงขายของ ช่วงพูดคั่น และสปอนเซอร์อัตโนมัติ",
                        isOn: $settings.sponsorBlockEnabled
                    )

                    if settings.sponsorBlockEnabled {
                        dividerLine
                        settingsToggleRow(
                            icon: "music.note.tv",
                            iconColor: amberFg,
                            title: "ข้ามช่วงพูดนอกเรื่อง / อินโทรใน MV",
                            subtitle: "กระโดดเข้าเพลงทันทีเมื่อ MV มีฉากพูดยาวๆ",
                            isOn: $settings.sponsorSkipNonMusic
                        )
                    }

                    dividerLine

                    settingsToggleRow(
                        icon: "hand.thumbsdown.fill",
                        iconColor: blueFg,
                        title: "แสดงยอดถูกใจ / ไม่ถูกใจ (RYD)",
                        subtitle: "แสดงสถิติถูกใจ-ไม่ถูกใจของชุมชนในหน้าเล่นเพลง",
                        isOn: $settings.returnDislikeEnabled
                    )

                    dividerLine

                    Button {
                        onOpenShield?()
                    } label: {
                        HStack(spacing: 10) {
                            iconBadge("slider.horizontal.3", color: emeraldFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ตั้งค่าบล็อกโฆษณาขั้นสูง")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text("ระดับการบล็อก (\(settings.shieldLevel.uppercased())) • รายการโดเมน")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textMuted)
                        }
                        .padding(12)
                    }
                }

                // MARK: 4. Advanced & App Updates (Collapsed cleanly by default)
                VStack(spacing: 0) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showAdvancedSection.toggle()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            iconBadge("wrench.and.screwdriver.fill", color: textMuted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ตั้งค่าขั้นสูง & อัปเดตแอป")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text("ซ่อน Shorts • ล้างแคช • เวอร์ชัน v\(updater.currentVersion)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                            }
                            Spacer()
                            Image(systemName: showAdvancedSection ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textMuted)
                        }
                        .padding(12)
                    }

                    if showAdvancedSection {
                        dividerLine

                        // WebView YouTube Session for 403 Bypass
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                iconBadge("person.crop.circle.badge.checkmark", color: hasSignedInWebSession ? emeraldFg : blueFg)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("ใช้บัญชี YouTube จากแท็บเว็บ")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text(hasSignedInWebSession ? "ล็อกอินแล้ว" : "ยังไม่ล็อกอิน")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(hasSignedInWebSession ? emeraldBg : bgBtn)
                                            .foregroundColor(hasSignedInWebSession ? emeraldFg : textMuted)
                                            .clipShape(Capsule())
                                    }
                                    Text("ช่วยข้าม Error 403 เมื่อดาวน์โหลดเพลงลิขสิทธิ์")
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                }
                                Spacer(minLength: 6)
                                Toggle("", isOn: $settings.useWebSessionForYouTube)
                                    .labelsHidden()
                                    .tint(crimson)
                            }

                            if let onLogin = onOpenYouTubeLogin {
                                Button {
                                    onLogin()
                                } label: {
                                    Label(
                                        hasSignedInWebSession ? "เปิดแท็บ YouTube (จัดการบัญชี)" : "เปิด YouTube ในแท็บเว็บเพื่อล็อกอิน",
                                        systemImage: "safari.fill"
                                    )
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(blueBg)
                                    .foregroundColor(blueFg)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .padding(12)

                        dividerLine

                        // OLED Pure Black Theme
                        settingsToggleRow(
                            icon: "circle.lefthalf.filled",
                            iconColor: .white,
                            title: "ธีมดำสนิท (OLED Pure Black)",
                            subtitle: "เปลี่ยนพื้นหลังเป็นสีดำล้วน ประหยัดแบตจอ OLED",
                            isOn: $settings.oledPureBlackEnabled
                        )

                        dividerLine

                        // Prevent Screen Auto-Lock
                        settingsToggleRow(
                            icon: "sun.max.fill",
                            iconColor: amberFg,
                            title: "ไม่ให้หน้าจอดับขณะเปิดแอป",
                            subtitle: "เหมาะสำหรับเปิดดูเนื้อเพลงหรือตั้งจอบนรถ",
                            isOn: Binding(
                                get: { settings.preventScreenSleep },
                                set: { newVal in
                                    settings.preventScreenSleep = newVal
                                    player.applyScreenSleepSetting()
                                }
                            )
                        )

                        dividerLine

                        // Hide Shorts toggle
                        settingsToggleRow(
                            icon: "eye.slash.fill",
                            iconColor: amberFg,
                            title: "ซ่อนคลิปสั้น (YouTube Shorts)",
                            subtitle: "กรองคลิปสั้นไม่เกิน 60 วินาทีออกจากหน้าแรก",
                            isOn: Binding(
                                get: { settings.hideYouTubeShorts },
                                set: { newVal in
                                    if newVal != settings.hideYouTubeShorts {
                                        player.toggleHideShorts()
                                    }
                                }
                            )
                        )

                        dividerLine

                        // Browser UA Mode
                        VStack(alignment: .leading, spacing: 8) {
                            Text("รูปแบบการแสดงหน้าเว็บสำรอง")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                            HStack(spacing: 7) {
                                uaModeBtn("อัตโนมัติ", mode: "auto")
                                uaModeBtn("มือถือ", mode: "mobile")
                                uaModeBtn("คอมพิวเตอร์", mode: "desktop")
                            }
                        }
                        .padding(12)

                        dividerLine

                        // Clean Cache
                        Button {
                            player.cleanCache()
                        } label: {
                            HStack(spacing: 10) {
                                iconBadge("sparkles", color: amberFg)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("ล้างแคชและคืนพื้นที่เครื่อง")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text("ไม่ลบเพลย์ลิสต์หรือไฟล์ที่ดาวน์โหลดไว้")
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                }
                                Spacer()
                            }
                            .padding(12)
                        }

                        dividerLine

                        // OTA & App Updates
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("อัปเดตแอป")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                Spacer()
                                Text("v\(updater.currentVersion) • OTA \(otaManager.installedVersion)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(textMuted)
                            }

                            Button {
                                Task { await player.syncOTAAndReload() }
                            } label: {
                                HStack {
                                    if otaManager.isUpdating {
                                        ProgressView().tint(emeraldFg)
                                        Text("กำลังอัปเดตข้อมูลล่าสุด...")
                                    } else {
                                        Image(systemName: "bolt.horizontal.circle.fill")
                                        Text("อัปเดตสดในแอป (ไม่ต้องลง .ipa ใหม่)")
                                    }
                                }
                                .font(.system(size: 12.5, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(emeraldBg)
                                .foregroundColor(emeraldFg)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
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
                                        Text("กำลังตรวจสอบเวอร์ชันใหม่...")
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                        Text("เช็คเวอร์ชันใหม่ (GitHub Release)")
                                    }
                                }
                                .font(.system(size: 12.5, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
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
                                        Text("พบเวอร์ชันใหม่ v\(info.latestVersion)")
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
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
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
                                .font(.system(size: 11.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(bgBtn)
                                .foregroundColor(copiedSource ? emeraldFg : .white.opacity(0.85))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .padding(12)
                    }
                }
                .background(bgCard)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 0.7))
            }
            .padding(14)
            .padding(.bottom, 16)
        }
        .background(bgDark)
        .onAppear {
            Task {
                hasSignedInWebSession = await YouTubeNativeService.hasSignedInWebYouTubeSession()
            }
        }
    }

    // MARK: - Reusable Clean Settings Components

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(textMuted)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 0.7))
        }
    }

    private func settingsToggleRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 10) {
            iconBadge(icon, color: iconColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(crimson)
        }
        .padding(12)
    }

    private func iconBadge(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(color)
            .frame(width: 32, height: 32)
            .background(color.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(border.opacity(0.8))
            .frame(height: 0.6)
            .padding(.leading, 54)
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

    private func uaModeBtn(_ title: String, mode: String) -> some View {
        let active = settings.userAgentMode == mode
        return Button {
            player.setUserAgentMode(mode)
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? crimson : bgBtn)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}
