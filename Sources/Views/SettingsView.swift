import SwiftUI

struct SettingsView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var settings: AppSettings
    @ObservedObject var auth: YouTubeAuthService
    @State private var showSignOutConfirm = false

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgBtn = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let emeraldBg = Color(red: 20/255, green: 52/255, blue: 32/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    private var appVersionText: String {
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "3.1.0"
        return "KONG_TUBE v\(ver)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("ตั้งค่า")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)

                // 0. Google / YouTube Account
                groupBox(title: "บัญชี Google / YouTube") {
                    if auth.isSignedIn {
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                if let url = URL(string: auth.accountAvatarUrl), !auth.accountAvatarUrl.isEmpty {
                                    AsyncImage(url: url) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            badge("person.crop.circle.fill", color: emeraldFg)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(emeraldFg, lineWidth: 1.5))
                                } else {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.system(size: 38))
                                        .foregroundColor(emeraldFg)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(auth.accountName.isEmpty ? "บัญชี YouTube" : auth.accountName)
                                            .font(.system(size: 14.5, weight: .bold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text("เชื่อมต่อแล้ว")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(emeraldBg)
                                            .foregroundColor(emeraldFg)
                                            .clipShape(Capsule())
                                    }
                                    Text(auth.accountHandle.isEmpty ? "ดึงฟีดส่วนตัว ประวัติ และเพลย์ลิสต์อัตโนมัติ" : auth.accountHandle)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }

                            HStack(spacing: 8) {
                                Button {
                                    Task {
                                        await auth.refreshAuthState()
                                        player.showToast("อัปเดตสถานะบัญชีแล้ว")
                                    }
                                } label: {
                                    Label("อัปเดตสถานะ", systemImage: "arrow.clockwise")
                                        .font(.system(size: 12, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(bgBtn)
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }

                                Button {
                                    showSignOutConfirm = true
                                } label: {
                                    Label("ออกจากระบบ", systemImage: "rectangle.portrait.and.arrow.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(crimson.opacity(0.18))
                                        .foregroundColor(crimson)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                            }
                        }
                        .padding(12)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                badge("person.crop.circle.badge.plus", color: crimson)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("เข้าสู่ระบบบัญชี Google / YouTube")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text("ดึงเพลงและวิดีโอที่ฟังประจำ ประวัติการดู และเพลย์ลิสต์ส่วนตัวมาแสดงหน้าแรก")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(textMuted)
                                }
                            }
                            Button {
                                auth.showLoginSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.right.circle.fill")
                                    Text("เข้าสู่ระบบด้วยบัญชี Google")
                                }
                                .font(.system(size: 13.5, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(crimson)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding(12)
                    }
                }

                // 1. Playback
                groupBox(title: "การฟังเพลงและวิดีโอ") {
                    toggleRow(
                        icon: settings.audioOnlyMode ? "headphones" : "play.tv.fill",
                        color: settings.audioOnlyMode ? emeraldFg : crimson,
                        title: "ฟังเฉพาะเสียง (ประหยัดแบต)",
                        subtitle: "ซ่อนภาพวิดีโอ แสดงเฉพาะรูปปกเพลง",
                        isOn: $settings.audioOnlyMode
                    )
                    divider

                    toggleRow(
                        icon: "forward.frame.fill",
                        color: amberFg,
                        title: "ข้ามสปอนเซอร์ / ช่วงพูดใน MV (SponsorBlock)",
                        subtitle: "กระโดดข้ามช่วงขายของและช่วงพูดคั่นอัตโนมัติ",
                        isOn: $settings.sponsorBlockEnabled
                    )
                    divider

                    // Sleep Timer
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            badge("timer", color: amberFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ตั้งเวลาปิดเพลงอัตโนมัติ")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(player.sleepBadge == nil ? "ปิดอยู่" : "จะหยุดใน: \(player.sleepBadge!)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(player.sleepBadge == nil ? textMuted : crimson)
                            }
                            Spacer()
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                            chipBtn("ปิด", active: player.sleepBadge == nil) { player.cancelSleepTimer() }
                            chipBtn("จบเพลงนี้", active: player.sleepAtEndOfTrack) { player.setSleepAtEndOfTrack() }
                            chipBtn("15 นาที", active: player.sleepSelectedMinutes == 15) { player.setSleepTimer(minutes: 15) }
                            chipBtn("30 นาที", active: player.sleepSelectedMinutes == 30) { player.setSleepTimer(minutes: 30) }
                            chipBtn("45 นาที", active: player.sleepSelectedMinutes == 45) { player.setSleepTimer(minutes: 45) }
                            chipBtn("60 นาที", active: player.sleepSelectedMinutes == 60) { player.setSleepTimer(minutes: 60) }
                        }
                    }
                    .padding(12)
                    divider

                    // Speed
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ความเร็วการเล่น (\(String(format: "%.2fx", settings.playbackSpeed)))")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(.white)
                        HStack(spacing: 6) {
                            ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                                let active = abs(settings.playbackSpeed - rate) < 0.02
                                chipBtn(rate == 1.0 ? "1.0x" : String(format: "%.2gx", rate), active: active) {
                                    player.setSpeed(rate)
                                }
                            }
                        }
                    }
                    .padding(12)
                }

                // 2. Screen & Riding
                groupBox(title: "หน้าจอและการใช้งานบนรถ") {
                    Button {
                        player.showBlackoutOverlay = true
                    } label: {
                        HStack(spacing: 10) {
                            badge("moon.fill", color: emeraldFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("โหมดพักจอดำ OLED (กันมือลั่น)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text("ปิดแสงหน้าจอขณะฟังเพลง แตะค้างเพื่อปลดล็อก")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12))
                                .foregroundColor(textMuted)
                        }
                        .padding(12)
                    }
                    divider

                    toggleRow(
                        icon: "sun.max.fill",
                        color: amberFg,
                        title: "ไม่ให้หน้าจอดับขณะเปิดแอป",
                        subtitle: "เปิดหน้าจอค้างไว้เมื่อวางบนรถ",
                        isOn: $settings.preventScreenSleep
                    )
                }

                // 3. Maintenance
                groupBox(title: "ระบบและแคช") {
                    Button {
                        player.engine.clearCache()
                        URLCache.shared.removeAllCachedResponses()
                        player.showToast("ล้างแคชเรียบร้อยแล้ว")
                    } label: {
                        HStack(spacing: 10) {
                            badge("sparkles", color: amberFg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ล้างแคชและคืนพื้นที่เครื่อง")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text("ไม่ลบเพลย์ลิสต์หรือประวัติของคุณ")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                            }
                            Spacer()
                        }
                        .padding(12)
                    }
                    divider

                    HStack {
                        Text("เวอร์ชันแอป")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(textMuted)
                        Spacer()
                        Text(appVersionText)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .padding(12)
                }
            }
            .padding(14)
        }
        .background(bgDark)
        .confirmationDialog("ออกจากระบบบัญชี Google / YouTube?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("ออกจากระบบ", role: .destructive) {
                Task {
                    await auth.signOut()
                    player.showToast("ออกจากระบบเรียบร้อยแล้ว")
                }
            }
            Button("ยกเลิก", role: .cancel) {}
        }
    }

    private func groupBox<C: View>(title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(textMuted)
                .padding(.horizontal, 4)
            VStack(spacing: 0) { content() }
                .background(bgCard)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 0.7))
        }
    }

    private func toggleRow(icon: String, color: Color, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            badge(icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                Text(subtitle).font(.system(size: 11.5)).foregroundColor(textMuted)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn).labelsHidden().tint(crimson)
        }
        .padding(12)
    }

    private func badge(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(color)
            .frame(width: 32, height: 32)
            .background(color.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var divider: some View {
        Rectangle().fill(border.opacity(0.8)).frame(height: 0.6).padding(.leading, 54)
    }

    private func chipBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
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
}
