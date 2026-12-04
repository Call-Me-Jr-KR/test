import SwiftUI
import UniformTypeIdentifiers

struct RadioNativeView: View {
    @ObservedObject var player: NativePlayerController

    @State private var customStreamUrl: String = ""
    @State private var showAudioPicker: Bool = false

    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 26/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("KONG_TUBE Radio")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                        Text("สตรีมเสียงตรง Native AVPlayer • ปิดจอฟังได้ 24 ชม.")
                            .font(.system(size: 11.5))
                            .foregroundColor(textMuted)
                    }
                    Spacer()
                    Text("Ultra-Light")
                        .font(.system(size: 10.5, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(emeraldBg)
                        .foregroundColor(emeraldFg)
                        .clipShape(Capsule())
                }

                // 24/7 Radio Stations Grid
                VStack(alignment: .leading, spacing: 8) {
                    Text("สถานีวิทยุสตรีมตรง 24 ชม.")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(textMuted)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                        ForEach(RadioStation.presets) { station in
                            let active = player.sourceKind == .radio && player.currentRadioStation?.id == station.id
                            Button {
                                player.playRadioStation(station)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Image(systemName: active && player.isPlaying ? "waveform" : "dot.radiowaves.left.and.right")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(active ? crimson : emeraldFg)
                                        Spacer()
                                        if active {
                                            Text("ON AIR")
                                                .font(.system(size: 9, weight: .heavy))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(crimson)
                                                .foregroundColor(.white)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(station.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(station.desc)
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(11)
                                .background(active ? crimsonBg.opacity(0.6) : bgCard)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(active ? crimson.opacity(0.7) : border, lineWidth: 1)
                                )
                            }
                        }
                    }
                }

                // Custom Stream URL
                VStack(alignment: .leading, spacing: 8) {
                    Text("ลิงก์สตรีมเสียงโดยตรง (MP3 / AAC / Icecast / M3U8)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(textMuted)

                    HStack(spacing: 8) {
                        TextField("https://stream.example/radio.mp3", text: $customStreamUrl)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(border, lineWidth: 1))

                        Button {
                            let u = customStreamUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !u.isEmpty else { return }
                            player.playRadioStation(RadioStation(id: u, name: "Custom Stream", desc: u, streamUrl: u))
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

                // Local iPhone Audio Files (Files App)
                VStack(alignment: .leading, spacing: 8) {
                    Text("ไฟล์เพลงใน iPhone (แอป Files)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(textMuted)

                    Button {
                        showAudioPicker = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(emeraldFg)
                            Text("แตะเพื่อเลือกไฟล์เพลง (MP3 / M4A / FLAC / WAV)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5]))
                                .foregroundColor(border)
                        )
                    }

                    if !player.localTracks.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(Array(player.localTracks.enumerated()), id: \.element.id) { idx, track in
                                let active = player.sourceKind == .localFile && player.currentLocalIndex == idx
                                Button {
                                    player.playLocalTrack(at: idx)
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(active ? "▶" : "\(idx + 1).")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(active ? emeraldFg : textMuted)
                                            .frame(width: 24, alignment: .leading)
                                        Text(track.title)
                                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                                            .foregroundColor(active ? emeraldFg : .white)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(10)
                                    .background(active ? emeraldBg.opacity(0.6) : bgCard)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(bgDark)
        .fileImporter(
            isPresented: $showAudioPicker,
            allowedContentTypes: [UTType.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                player.importAndPlayLocalFiles(urls: urls)
            }
        }
    }
}
