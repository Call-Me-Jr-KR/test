import SwiftUI

struct RadioNativeView: View {
    @ObservedObject var player: NativePlayerController

    @State private var customStreamUrl: String = ""
    @State private var showCustomStreamInput: Bool = false
    @FocusState private var streamUrlFocused: Bool

    private let gridColumns = [GridItem(.adaptive(minimum: 155), spacing: 10)]

    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 26/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("วิทยุออนไลน์ 24 ชม.")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(.white)
                        Text("แตะเลือกสถานีเพื่อฟังได้ทันที • ปิดหน้าจอฟังต่อได้")
                            .font(.system(size: 12))
                            .foregroundColor(textMuted)
                    }
                    Spacer()
                }

                // 24/7 Radio Stations Grid
                LazyVGrid(columns: gridColumns, spacing: 10) {
                    ForEach(RadioStation.presets) { station in
                        let active = player.sourceKind == .radio && player.currentRadioStation?.id == station.id
                        Button {
                            player.playRadioStation(station)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Image(systemName: active && player.isPlaying ? "waveform" : "dot.radiowaves.left.and.right")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(active ? crimson : emeraldFg)
                                    Spacer()
                                    if active {
                                        Text("กำลังฟัง")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(crimson)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(station.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(station.desc)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(textMuted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(active ? crimsonBg.opacity(0.6) : bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13)
                                    .stroke(active ? crimson.opacity(0.75) : border, lineWidth: 1)
                            )
                        }
                    }
                }

                // Collapsible Custom Radio Stream URL (hidden by default so page stays clean)
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showCustomStreamInput.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(crimson)
                            Text("เพิ่มลิงก์สถานีวิทยุเอง")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                            Spacer()
                            Image(systemName: showCustomStreamInput ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textMuted)
                        }
                        .padding(12)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.8))
                    }

                    if showCustomStreamInput {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("รองรับลิงก์สตรีมเสียง MP3 / AAC / M3U8")
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)

                            HStack(spacing: 8) {
                                TextField("https://stream.example/radio.mp3", text: $customStreamUrl)
                                    .font(.system(size: 13))
                                    .foregroundColor(.white)
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                    .keyboardType(.URL)
                                    .submitLabel(.go)
                                    .focused($streamUrlFocused)
                                    .onSubmit {
                                        playCustomStream()
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 38)
                                    .background(bgDark)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(border, lineWidth: 1))

                                Button {
                                    playCustomStream()
                                } label: {
                                    Text("เล่น")
                                        .font(.system(size: 13, weight: .bold))
                                        .padding(.horizontal, 16)
                                        .frame(height: 38)
                                        .background(crimson)
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                            }
                        }
                        .padding(12)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.8))
                    }
                }
            }
            .padding(14)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(bgDark)
    }

    private func playCustomStream() {
        streamUrlFocused = false
        var u = customStreamUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return }
        if !u.lowercased().hasPrefix("http://") && !u.lowercased().hasPrefix("https://") {
            u = "https://\(u)"
        }
        guard let parsed = URL(string: u),
              let host = parsed.host, !host.isEmpty else {
            player.showToast("ลิงก์สตรีมไม่ถูกต้อง")
            return
        }
        player.playRadioStation(RadioStation(id: u, name: host, desc: u, streamUrl: u))
    }
}
