import SwiftUI
import UniformTypeIdentifiers

struct PlaylistSheetView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var settings: AppSettings

    @State private var showNewPlaylistAlert = false
    @State private var showRenameAlert = false
    @State private var showDeletePlaylistConfirm = false
    @State private var showAddUrlAlert = false
    @State private var showImportYTAlert = false
    @State private var showFileImporter = false
    @State private var isImportingYT = false
    @State private var statusBanner: String? = nil
    @State private var statusBannerIsError: Bool = false
    @State private var bannerTask: Task<Void, Never>? = nil
    @State private var editMode: EditMode = .inactive
    @State private var exportFileURL: URL? = nil

    @State private var inputName = ""
    @State private var inputUrl = ""
    @State private var inputTrackTitle = ""
    @State private var inputYTPlaylistUrl = ""

    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 24/255)
    private let bgChip = Color(red: 39/255, green: 39/255, blue: 39/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 46/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)

    var body: some View {
        VStack(spacing: 10) {
            // Header row: title + playlist actions menu
            HStack(spacing: 10) {
                Text(playlistStore.activePlaylist.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                if !playlistStore.activePlaylist.tracks.isEmpty {
                    Button {
                        withAnimation {
                            editMode = (editMode == .active) ? .inactive : .active
                        }
                    } label: {
                        Text(editMode == .active ? "เสร็จสิ้น" : "จัดเรียง")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(editMode == .active ? crimson : bgChip)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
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

                    if let exportUrl = exportFileURL {
                        ShareLink(item: exportUrl) {
                            Label("Export playlists.json (ส่งไป PC/แชร์)", systemImage: "square.and.arrow.up")
                        }
                    }

                    Divider()

                    if playlistStore.playlists.count > 1 {
                        Button(role: .destructive) {
                            showDeletePlaylistConfirm = true
                        } label: {
                            Label("ลบเพลย์ลิสต์นี้", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white.opacity(0.85))
                }
                .accessibilityLabel("เมนูเพลย์ลิสต์")
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            // Status / Import feedback banner
            if isImportingYT {
                HStack(spacing: 8) {
                    ProgressView().tint(crimson)
                    Text("กำลังดึงรายชื่อเพลงจาก YouTube Playlist...")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(bgCard)
            } else if let msg = statusBanner {
                Text(msg)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(statusBannerIsError ? crimson : emeraldFg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background((statusBannerIsError ? crimsonBg : emeraldBg).opacity(0.75))
            }

            // Horizontal playlist selector chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(playlistStore.playlists) { pl in
                        let selected = pl.id == playlistStore.activePlaylistId
                        Button {
                            playlistStore.selectPlaylist(pl.id)
                            player.resetPlaylistPlaybackState()
                        } label: {
                            Text("\(pl.name) (\(pl.tracks.count))")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(selected ? crimson : bgChip)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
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
                            .background(bgCard)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(border, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 14)
            }

            // Playback & Import action row
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let trackCount = playlistStore.activePlaylist.tracks.count
                    Button {
                        guard trackCount > 0 else { return }
                        let startIdx = settings.shuffleEnabled ? Int.random(in: 0..<trackCount) : 0
                        player.startPlaylistFrom(index: startIdx)
                    } label: {
                        Label("เล่นทั้งหมด", systemImage: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Capsule())
                    }
                    .disabled(trackCount == 0)
                    .opacity(trackCount == 0 ? 0.45 : 1)

                    Button {
                        settings.shuffleEnabled.toggle()
                    } label: {
                        Label("สุ่ม", systemImage: "shuffle")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(settings.shuffleEnabled ? crimsonBg : bgChip)
                            .foregroundColor(settings.shuffleEnabled ? crimson : .white)
                            .clipShape(Capsule())
                    }

                    Button {
                        settings.repeatPlaylist.toggle()
                    } label: {
                        Label("วนซ้ำ", systemImage: "repeat")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(settings.repeatPlaylist ? emeraldBg : bgChip)
                            .foregroundColor(settings.repeatPlaylist ? emeraldFg : .white)
                            .clipShape(Capsule())
                    }

                    Button {
                        inputYTPlaylistUrl = ""
                        showImportYTAlert = true
                    } label: {
                        Label("YT Playlist", systemImage: "tray.and.arrow.down.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(amberBg)
                            .foregroundColor(amberFg)
                            .clipShape(Capsule())
                    }
                    .disabled(isImportingYT)

                    Button {
                        inputUrl = ""
                        inputTrackTitle = ""
                        showAddUrlAlert = true
                    } label: {
                        Label("URL", systemImage: "link.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 14)
            }

            // Track List
            if playlistStore.activePlaylist.tracks.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 38))
                        .foregroundColor(.gray)
                    Text("ยังไม่มีเพลงในเพลย์ลิสต์นี้")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    Text("แตะปุ่ม ♥ ในหน้า Full Player หรือเมนู ⋯ บนคลิปหน้า Home หรือกด YT Playlist เพื่อดึงทั้งลิสต์")
                        .font(.caption)
                        .foregroundColor(.gray.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                Spacer()
            } else {
                List {
                    ForEach(Array(playlistStore.activePlaylist.tracks.enumerated()), id: \.element.id) { index, track in
                        let isPlayingThis = player.playlistPlaybackActive && player.currentTrackIndex == index
                        Button {
                            player.startPlaylistFrom(index: index)
                        } label: {
                            HStack(spacing: 10) {
                                if isPlayingThis {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(crimson)
                                        .frame(width: 24, alignment: .leading)
                                } else {
                                    Text("\(index + 1).")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.gray)
                                        .frame(width: 24, alignment: .leading)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.system(size: 14, weight: isPlayingThis ? .semibold : .regular))
                                        .foregroundColor(isPlayingThis ? crimson : .white)
                                        .lineLimit(1)
                                    Text(track.url)
                                        .font(.system(size: 11))
                                        .foregroundColor(.gray)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 3)
                        }
                        .listRowBackground(isPlayingThis ? crimsonBg.opacity(0.7) : bgCard)
                        .listRowSeparatorTint(border)
                    }
                    .onDelete { offsets in
                        player.removePlaylistTracks(at: offsets)
                    }
                    .onMove { source, destination in
                        player.movePlaylistTracks(from: source, to: destination)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, $editMode)
            }
        }
        .background(bgDark)
        .onAppear {
            if exportFileURL == nil {
                exportFileURL = playlistStore.exportCompatibleJSONURL()
            }
        }
        .onChange(of: playlistStore.playlists) { _ in
            exportFileURL = playlistStore.exportCompatibleJSONURL()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [UTType.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let first = urls.first {
                    Task {
                        let res = await playlistStore.importJSONAsync(from: first)
                        if res.importedPlaylists > 0 || res.importedTracks > 0 {
                            flashBanner("นำเข้าสำเร็จ: +\(res.importedPlaylists) เพลย์ลิสต์, +\(res.importedTracks) เพลง", isError: false)
                        } else {
                            flashBanner("ไม่พบเพลงใหม่ในไฟล์ JSON นี้", isError: true)
                        }
                    }
                }
            case .failure:
                flashBanner("ไม่สามารถเปิดไฟล์ JSON ได้", isError: true)
            }
        }
        .confirmationDialog("ลบเพลย์ลิสต์ \"\(playlistStore.activePlaylist.name)\"?", isPresented: $showDeletePlaylistConfirm, titleVisibility: .visible) {
            Button("ลบเพลย์ลิสต์นี้", role: .destructive) {
                if playlistStore.deleteActivePlaylist() {
                    player.resetPlaylistPlaybackState()
                    flashBanner("ลบเพลย์ลิสต์เรียบร้อย", isError: false)
                }
            }
            Button("ยกเลิก", role: .cancel) {}
        }
        .alert("สร้างเพลย์ลิสต์ใหม่", isPresented: $showNewPlaylistAlert) {
            TextField("ชื่อเพลย์ลิสต์ (เช่น FPS Hype)", text: $inputName)
            Button("สร้าง") {
                if playlistStore.createPlaylist(name: inputName) != nil {
                    player.resetPlaylistPlaybackState()
                }
            }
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
                let u = inputUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !u.isEmpty else {
                    flashBanner("กรุณากรอกลิงก์เพลง", isError: true)
                    return
                }
                let ok = playlistStore.addTrack(
                    title: inputTrackTitle.isEmpty ? u : inputTrackTitle,
                    url: u
                )
                flashBanner(ok ? "เพิ่มเพลงเข้าลิสต์แล้ว" : "เพลงนี้มีอยู่ในลิสต์แล้ว", isError: !ok)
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
            Text("รองรับเพลย์ลิสต์และ YouTube Mix ที่ตั้งเป็น Public หรือ Unlisted")
        }
    }

    private func importYouTubePlaylist(url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isImportingYT else { return }
        isImportingYT = true
        statusBanner = nil

        Task {
            if let pid = YouTubeNativeService.extractPlaylistId(from: trimmed) {
                let fetched = await YouTubeNativeService.fetchPlaylistTracks(playlistId: pid)
                if !fetched.tracks.isEmpty {
                    isImportingYT = false
                    let tracks = fetched.tracks.map { PlaylistTrack(title: $0.title, url: $0.watchUrl) }
                    playlistStore.createPlaylist(name: fetched.title, tracks: tracks)
                    player.resetPlaylistPlaybackState()
                    flashBanner("ดึงสำเร็จ: \"\(fetched.title)\" (\(tracks.count) เพลง)", isError: false)
                    return
                }
            }

            do {
                let imported = try await YouTubePlaylistImporter.importFromUrl(trimmed)
                isImportingYT = false
                playlistStore.createPlaylist(name: imported.title, tracks: imported.tracks)
                player.resetPlaylistPlaybackState()
                flashBanner("ดึงสำเร็จ: \"\(imported.title)\" (\(imported.tracks.count) เพลง)", isError: false)
            } catch {
                isImportingYT = false
                flashBanner(error.localizedDescription, isError: true)
            }
        }
    }

    private func flashBanner(_ text: String, isError: Bool = false) {
        statusBanner = text
        statusBannerIsError = isError
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            if statusBanner == text {
                statusBanner = nil
            }
        }
    }
}
