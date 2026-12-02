import SwiftUI
import UniformTypeIdentifiers

struct PlaylistSheetView: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showNewPlaylistAlert = false
    @State private var showRenameAlert = false
    @State private var showAddUrlAlert = false
    @State private var showImportYTAlert = false
    @State private var showFileImporter = false
    @State private var isImportingYT = false
    @State private var statusBanner: String? = nil

    @State private var inputName = ""
    @State private var inputUrl = ""
    @State private var inputTrackTitle = ""
    @State private var inputYTPlaylistUrl = ""

    private let bgDark = Color(red: 13/255, green: 17/255, blue: 23/255)
    private let bgCard = Color(red: 20/255, green: 25/255, blue: 34/255)
    private let border = Color(red: 38/255, green: 46/255, blue: 58/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // Status / Import feedback banner
                if isImportingYT {
                    HStack(spacing: 8) {
                        ProgressView().tint(emeraldFg)
                        Text("กำลังดึงรายชื่อเพลงจาก YouTube Playlist...")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(emeraldFg)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(emeraldBg.opacity(0.6))
                } else if let msg = statusBanner {
                    Text(msg)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(emeraldFg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(emeraldBg.opacity(0.6))
                }

                // Horizontal playlist selector pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(playlistStore.playlists) { pl in
                            let selected = pl.id == playlistStore.activePlaylistId
                            Button {
                                playlistStore.selectPlaylist(pl.id)
                                browser.currentTrackIndex = -1
                                browser.playlistPlaybackActive = false
                            } label: {
                                Text("\(pl.name) (\(pl.tracks.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(selected ? blueBg : bgCard)
                                    .foregroundColor(selected ? blueFg : .white)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(selected ? blueFg.opacity(0.6) : border, lineWidth: 1))
                            }
                        }

                        Button {
                            inputName = ""
                            showNewPlaylistAlert = true
                        } label: {
                            Label("New", systemImage: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(emeraldBg)
                                .foregroundColor(emeraldFg)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.top, 8)

                // Controls row: Play / Shuffle / Repeat / + Save / + YT List / + URL
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            browser.startPlaylistFrom(index: 0)
                            dismiss()
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(blueBg)
                                .foregroundColor(blueFg)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            settings.shuffleEnabled.toggle()
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(settings.shuffleEnabled ? emeraldBg : bgCard)
                                .foregroundColor(settings.shuffleEnabled ? emeraldFg : .gray)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))
                        }

                        Button {
                            settings.repeatPlaylist.toggle()
                        } label: {
                            Label("Repeat", systemImage: "repeat")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(settings.repeatPlaylist ? emeraldBg : bgCard)
                                .foregroundColor(settings.repeatPlaylist ? emeraldFg : .gray)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))
                        }

                        Button {
                            browser.saveCurrentSong()
                            flashBanner("บันทึกเพลงที่เปิดอยู่แล้ว")
                        } label: {
                            Label("Save", systemImage: "plus.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(emeraldBg)
                                .foregroundColor(emeraldFg)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            inputYTPlaylistUrl = ""
                            showImportYTAlert = true
                        } label: {
                            Label("YT Playlist", systemImage: "tray.and.arrow.down.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(amberBg)
                                .foregroundColor(amberFg)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            inputUrl = ""
                            inputTrackTitle = ""
                            showAddUrlAlert = true
                        } label: {
                            Label("URL", systemImage: "link.badge.plus")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(bgCard)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 14)
                }

                // Track List
                if playlistStore.activePlaylist.tracks.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 36))
                            .foregroundColor(.gray)
                        Text("ยังไม่มีเพลงในเพลย์ลิสต์นี้")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        Text("กด + Save หรือกด YT Playlist เพื่อดึงทั้งลิสต์จาก YouTube")
                            .font(.caption)
                            .foregroundColor(.gray.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(Array(playlistStore.activePlaylist.tracks.enumerated()), id: \.element.id) { index, track in
                            let isPlayingThis = browser.playlistPlaybackActive && browser.currentTrackIndex == index
                            Button {
                                browser.startPlaylistFrom(index: index)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Text(isPlayingThis ? "▶" : "\(index + 1).")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(isPlayingThis ? emeraldFg : .gray)
                                        .frame(width: 24, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.system(size: 14, weight: isPlayingThis ? .semibold : .regular))
                                            .foregroundColor(isPlayingThis ? emeraldFg : .white)
                                            .lineLimit(1)
                                        Text(track.url)
                                            .font(.system(size: 11))
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(isPlayingThis ? emeraldBg.opacity(0.6) : bgCard)
                        }
                        .onDelete { offsets in
                            playlistStore.removeTracks(at: offsets)
                        }
                        .onMove { source, destination in
                            playlistStore.moveTracks(from: source, to: destination)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle(playlistStore.activePlaylist.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button {
                            inputName = playlistStore.activePlaylist.name
                            showRenameAlert = true
                        } label: {
                            Label("เปลี่ยนชื่อเพลย์ลิสต์", systemImage: "pencil")
                        }

                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Import playlists.json (จาก PC/iOS)", systemImage: "square.and.arrow.down")
                        }

                        if let exportUrl = playlistStore.exportCompatibleJSONURL() {
                            ShareLink(item: exportUrl) {
                                Label("Export playlists.json (ส่งไป PC/แชร์)", systemImage: "square.and.arrow.up")
                            }
                        }

                        Divider()

                        if playlistStore.playlists.count > 1 {
                            Button(role: .destructive) {
                                _ = playlistStore.deleteActivePlaylist()
                            } label: {
                                Label("ลบเพลย์ลิสต์นี้", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundColor(.white)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        EditButton()
                        Button("ปิด") { dismiss() }
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [UTType.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        let res = playlistStore.importJSON(from: first)
                        if res.importedPlaylists > 0 || res.importedTracks > 0 {
                            flashBanner("นำเข้าสำเร็จ: +\(res.importedPlaylists) เพลย์ลิสต์, +\(res.importedTracks) เพลง")
                        } else {
                            flashBanner("ไม่พบเพลงใหม่ในไฟล์ JSON นี้")
                        }
                    }
                case .failure:
                    flashBanner("ไม่สามารถเปิดไฟล์ JSON ได้")
                }
            }
            .alert("สร้างเพลย์ลิสต์ใหม่", isPresented: $showNewPlaylistAlert) {
                TextField("ชื่อเพลย์ลิสต์ (เช่น FPS Hype)", text: $inputName)
                Button("สร้าง") { playlistStore.createPlaylist(name: inputName) }
                Button("ยกเลิก", role: .cancel) {}
            }
            .alert("เปลี่ยนชื่อเพลย์ลิสต์", isPresented: $showRenameAlert) {
                TextField("ชื่อใหม่", text: $inputName)
                Button("บันทึก") { playlistStore.renameActivePlaylist(to: inputName) }
                Button("ยกเลิก", role: .cancel) {}
            }
            .alert("เพิ่มลิงก์เพลง", isPresented: $showAddUrlAlert) {
                TextField("ลิงก์ YouTube / SoundCloud / URL", text: $inputUrl)
                TextField("ชื่อเพลง (เว้นว่างได้)", text: $inputTrackTitle)
                Button("เพิ่ม") {
                    playlistStore.addTrack(
                        title: inputTrackTitle.isEmpty ? inputUrl : inputTrackTitle,
                        url: inputUrl
                    )
                }
                Button("ยกเลิก", role: .cancel) {}
            }
            .alert("Import เพลย์ลิสต์ YouTube ทั้งลิสต์", isPresented: $showImportYTAlert) {
                TextField("วางลิงก์ YouTube / YT Music Playlist", text: $inputYTPlaylistUrl)
                Button("ดึงเพลงทั้งหมด") {
                    importYouTubePlaylist(url: inputYTPlaylistUrl)
                }
                Button("ยกเลิก", role: .cancel) {}
            } message: {
                Text("รองรับเพลย์ลิสต์ที่ตั้งเป็น Public หรือ Unlisted")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func importYouTubePlaylist(url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isImportingYT = true
        statusBanner = nil

        Task {
            do {
                let imported = try await YouTubePlaylistImporter.importFromUrl(trimmed)
                isImportingYT = false
                playlistStore.createPlaylist(name: imported.title, tracks: imported.tracks)
                flashBanner("ดึงสำเร็จ: \"\(imported.title)\" (\(imported.tracks.count) เพลง)")
            } catch {
                isImportingYT = false
                flashBanner(error.localizedDescription)
            }
        }
    }

    private func flashBanner(_ text: String) {
        statusBanner = text
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if statusBanner == text {
                statusBanner = nil
            }
        }
    }
}
