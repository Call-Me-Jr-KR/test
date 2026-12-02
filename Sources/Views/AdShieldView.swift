import SwiftUI

struct AdShieldView: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var pulse = false
    @State private var newDomainText = ""

    private let bgDark = Color(red: 11/255, green: 11/255, blue: 14/255)
    private let bgCard = Color(red: 22/255, green: 22/255, blue: 26/255)
    private let bgChip = Color(red: 36/255, green: 36/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 54/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 60/255, green: 18/255, blue: 24/255)
    private let emerald = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let emeraldBg = Color(red: 18/255, green: 52/255, blue: 32/255)
    private let blue = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let amber = Color(red: 251/255, green: 191/255, blue: 36/255)

    private var activeColor: Color {
        guard settings.adBlockEnabled else { return Color.gray }
        return settings.shieldLevel == "nuclear" ? crimson : emerald
    }

    private var shieldStatusLabel: String {
        guard settings.adBlockEnabled else { return "SHIELD PAUSED" }
        switch settings.shieldLevel {
        case "nuclear": return "NUCLEAR ZERO-AD"
        case "standard": return "STANDARD SHIELD"
        default: return "AGGRESSIVE SHIELD"
        }
    }

    private var estimatedSavedMb: String {
        let mb = Double(settings.lifetimeBlockedCount) * 0.42
        return String(format: "%.1f MB", mb)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroShieldCore
                    presetPicker
                    telemetryGrid
                    layersSection
                    customDomainsSection
                    liveRadarSection
                }
                .padding(14)
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("KONG SHIELD")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("เสร็จสิ้น") { dismiss() }
                        .foregroundColor(.white)
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Animated Glowing Shield Core

    private var heroShieldCore: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    browser.toggleAdBlock()
                }
            } label: {
                ZStack {
                    if settings.adBlockEnabled {
                        Circle()
                            .stroke(activeColor.opacity(pulse ? 0.12 : 0.45), lineWidth: 2)
                            .frame(width: pulse ? 132 : 108, height: pulse ? 132 : 108)

                        Circle()
                            .fill(activeColor.opacity(0.14))
                            .frame(width: 98, height: 98)
                    }

                    Circle()
                        .fill(
                            LinearGradient(
                                colors: settings.adBlockEnabled
                                    ? [activeColor.opacity(0.32), bgCard]
                                    : [bgChip, bgCard],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 86, height: 86)
                        .overlay(Circle().stroke(activeColor.opacity(0.85), lineWidth: 2))
                        .shadow(color: activeColor.opacity(settings.adBlockEnabled ? 0.45 : 0), radius: 16)

                    Image(systemName: settings.adBlockEnabled ? "shield.lefthalf.filled" : "shield.slash.fill")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(activeColor)
                }
                .frame(height: 134)
            }

            VStack(spacing: 3) {
                Text(shieldStatusLabel)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundColor(activeColor)
                Text(settings.adBlockEnabled ? "ระบบป้องกัน 5 ชั้นทำงานเต็มรูปแบบ • แตะโล่เพื่อพักชั่วคราว" : "ปิดการบล็อกชั่วคราว • แตะโล่เพื่อเปิดป้องกันทันที")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(activeColor.opacity(0.35), lineWidth: 1))
    }

    // MARK: - 3 Protection Tier Presets

    private var presetPicker: some View {
        HStack(spacing: 8) {
            tierBtn("Standard", subtitle: "พื้นฐาน", level: "standard", color: blue)
            tierBtn("Aggressive", subtitle: "แนะนำ", level: "aggressive", color: emerald)
            tierBtn("Nuclear", subtitle: "ล้างบาง 100%", level: "nuclear", color: crimson)
        }
    }

    private func tierBtn(_ title: String, subtitle: String, level: String, color: Color) -> some View {
        let selected = settings.adBlockEnabled && settings.shieldLevel == level
        return Button {
            browser.applyShieldPreset(level)
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(selected ? .white : .gray)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(selected ? .white.opacity(0.85) : .gray.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(selected ? color.opacity(0.85) : bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? color : border, lineWidth: 1))
        }
    }

    // MARK: - Live Telemetry Metrics

    private var telemetryGrid: some View {
        HStack(spacing: 8) {
            statTile(value: "\(browser.sessionBlockedCount)", label: "บล็อกรอบนี้", color: emerald)
            statTile(value: "\(settings.lifetimeBlockedCount)", label: "บล็อกสะสม", color: crimson)
            statTile(value: estimatedSavedMb, label: "ประหยัดเน็ต", color: blue)
        }
    }

    private func statTile(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
    }

    // MARK: - 5-Layer Engine Switches

    private var layersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ระบบป้องกัน 5 ชั้น (ZERO-AD ENGINE)")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .foregroundColor(.gray)

            VStack(spacing: 0) {
                layerToggle(
                    icon: "bolt.shield.fill",
                    iconColor: crimson,
                    title: "YouTube Zero-Ad Engine",
                    subtitle: "ตัดโฆษณาจาก JSON/API ก่อนเล่น + ข้ามอัตโนมัติ 16x",
                    binding: Binding(
                        get: { settings.ytDeepPruner },
                        set: { settings.ytDeepPruner = $0; browser.applyShieldChanges() }
                    )
                )
                Divider().background(border)

                layerToggle(
                    icon: "lock.shield.fill",
                    iconColor: emerald,
                    title: "Anti-AdBlock Wall Killer",
                    subtitle: "ลบหน้าต่างแจ้งเตือนบังคับปิด AdBlock บน YouTube",
                    binding: Binding(
                        get: { settings.antiAdBlockKiller },
                        set: { settings.antiAdBlockKiller = $0; browser.applyShieldChanges() }
                    )
                )
                Divider().background(border)

                layerToggle(
                    icon: "eye.slash.fill",
                    iconColor: blue,
                    title: "Tracker & Telemetry Shield",
                    subtitle: "บล็อกตัวติดตาม 80+ เครือข่ายระดับ WebKit C++",
                    binding: Binding(
                        get: { settings.trackerShield },
                        set: { settings.trackerShield = $0; browser.applyShieldChanges() }
                    )
                )
                Divider().background(border)

                layerToggle(
                    icon: "hand.raised.fill",
                    iconColor: amber,
                    title: "Popup & Cookie Blocker",
                    subtitle: "บล็อกป๊อปอัปโฆษณา แบนเนอร์ Premium และแถบ Cookie",
                    binding: Binding(
                        get: { settings.annoyanceBlocker },
                        set: { settings.annoyanceBlocker = $0; browser.applyShieldChanges() }
                    )
                )
                Divider().background(border)

                layerToggle(
                    icon: "rectangle.stack.badge.minus",
                    iconColor: Color.purple,
                    title: "ซ่อน YouTube Shorts",
                    subtitle: "ตัดคลิปสั้น Shorts ออก โฟกัสเฉพาะเพลงและวิดีโอยาว",
                    binding: Binding(
                        get: { settings.hideYouTubeShorts },
                        set: { settings.hideYouTubeShorts = $0; browser.applyShieldChanges() }
                    )
                )
            }
            .background(bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
        }
    }

    private func layerToggle(icon: String, iconColor: Color, title: String, subtitle: String, binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(iconColor)
                    .frame(width: 30, height: 30)
                    .background(iconColor.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.gray)
                }
            }
        }
        .tint(emerald)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Custom Blocked Domains

    private var customDomainsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("บล็อกโดเมนเพิ่มเติมเอง (CUSTOM FILTER)")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .foregroundColor(.gray)

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    TextField("เช่น ads.example.com", text: $newDomainText)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(bgDark)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))

                    Button {
                        browser.addCustomBlockedDomain(newDomainText)
                        newDomainText = ""
                    } label: {
                        Text("+ บล็อก")
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

                if !settings.customBlockedDomains.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(settings.customBlockedDomains, id: \.self) { dom in
                                HStack(spacing: 5) {
                                    Text(dom)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.white)
                                    Button {
                                        browser.removeCustomBlockedDomain(dom)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundColor(.gray)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(bgChip)
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
        }
    }

    // MARK: - Live Threat Radar Log

    private var liveRadarSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("เรดาร์ตรวจจับแบบเรียลไทม์ (LIVE LOG)")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(.gray)
                Spacer()
                if !browser.recentShieldLogs.isEmpty || settings.lifetimeBlockedCount > 0 {
                    Button("ล้างสถิติ") {
                        browser.resetShieldStats()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(crimson)
                }
            }

            VStack(spacing: 0) {
                if browser.recentShieldLogs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(emerald)
                        Text("สะอาด 100% — เมื่อเปิด YouTube/เว็บเพลง รายการโฆษณาที่ถูกทำลายจะโชว์ที่นี่")
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                } else {
                    ForEach(browser.recentShieldLogs.prefix(15)) { entry in
                        HStack(spacing: 8) {
                            Text(entry.category)
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(badgeColor(for: entry.category).opacity(0.2))
                                .foregroundColor(badgeColor(for: entry.category))
                                .clipShape(RoundedRectangle(cornerRadius: 5))

                            Text(entry.detail)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)

                            Spacer()

                            if entry.count > 1 {
                                Text("×\(entry.count)")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(emerald)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        Divider().background(border)
                    }
                }
            }
            .background(bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
        }
    }

    private func badgeColor(for category: String) -> Color {
        switch category {
        case "YT-JSON", "YT-API", "YT-INIT": return crimson
        case "AD-SKIP", "POST-AD", "ANTI-WALL": return amber
        case "TRACKER": return blue
        default: return emerald
        }
    }
}
