import SwiftUI
import UniformTypeIdentifiers

private enum LibrarySegment: String, CaseIterable, Identifiable {
    case playlists
    case downloads
    case localFiles

    var id: String { rawValue }
    var title: String {
        switch self {
        case .playlists: return "เพลย์ลิสต์"
        case .downloads: return "ดาวน์โหลด"
        case .localFiles: return "ไฟล์ในเครื่อง"
        }
    }
}

struct PlaylistSheetView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var downloadManager: DownloadManager
    @ObservedObject var settings: AppSettings
    var onOpenFullPlayer: (() -> Void)? = nil

    @State private var activeSegment: LibrarySegment = .playlists
    @State private var downloadFilter: DownloadSource = .youtube
    @State private var downloadPendingDelete: DownloadedMediaItem? = nil

    @State private var showNewPlaylistAlert = false
    @State private var showRenameAlert = false
    @State private var showDeletePlaylistConfirm = false
    @State private var showClearLocalConfirm = false
    @State private var showAddUrlAlert = false
    @State private var showImportYTAlert = false
    @State private var showJsonImporter = false
    @State private var showAudioImporter = false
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

    private var bgDark: Color {
        settings.oledPureBlackEnabled
            ? Color.black
            : Color(red: 15/255, green: 15/255, blue: 15/255)
    }
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 26/255)
    private let bgChip = Color(red: 39/255, green: 39/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 50/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            // Top segmented category picker: Playlists / Downloads / Local Files
            librarySegmentHeader

            switch activeSegment {
            case .playlists:
                playlistsSectionView
            case .downloads:
                downloadsSectionView
            case .localFiles:
                localFilesSectionView
            }
        }
        .background(bgDark)
        .onAppear {
            if exportFileURL == nil {
                exportFileURL = playlistStore.exportCompatibleJSONURL()
            }
            downloadManager.refreshFromDisk()
        }
        .onChange(of: playlistStore.playlists) { _ in
            exportFileURL = playlistStore.exportCompatibleJSONURL()
        }
        .confirmationDialog(
            "ลบเพลย์ลิสต์ \"\(playlistStore.activePlaylist.name)\"?",
            isPresented: $showDeletePlaylistConfirm,
            titleVisibility: .visible
        ) {
            Button("ลบเพลย์ลิสต์นี้", role: .destructive) {
                if playlistStore.deleteActivePlaylist() {
                    player.resetPlaylistPlaybackState()
                    flashBanner("ลบเพลย์ลิสต์เรียบร้อย", isError: false)
                }
            }
            Button("ยกเลิก", role: .cancel) {}
        }
        .confirmationDialog(
            "ลบไฟล์ที่นำเข้าทั้งหมด?",
            isPresented: $showClearLocalConfirm,
            titleVisibility: .visible
        ) {
            Button("ลบทั้งหมด (\(player.localTracks.count) ไฟล์)", role: .destructive) {
                player.clearLocalTracks()
            }
            Button("ยกเลิก", role: .cancel) {}
        }
        .confirmationDialog(
            "ลบไฟล์นี้ออกจากเครื่อง?",
            isPresented: Binding(
                get: { downloadPendingDelete != nil },
                set: { if !$0 { downloadPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = downloadPendingDelete {
                Button("ลบไฟล์ \"\(target.title.prefix(24))\"", role: .destructive) {
                    player.stopIfPlayingDownloadedItem(target.id)
                    downloadManager.deleteItem(target)
                    downloadPendingDelete = nil
                }
            }
            Button("ยกเลิก", role: .cancel) {
                downloadPendingDelete = nil
            }
        }
        .alert("สร้างเพลย์ลิสต์ใหม่", isPresented: $showNewPlaylistAlert) {
            TextField("ชื่อเพลย์ลิสต์ (เช่น เพลงขับรถ)", text: $inputName)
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
        .alert("เพิ่มเพลงจากลิงก์", isPresented: $showAddUrlAlert) {
            TextField("วางลิงก์ YouTube / SoundCloud", text: $inputUrl)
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
        .alert("นำเข้าเพลย์ลิสต์ YouTube", isPresented: $showImportYTAlert) {
            TextField("วางลิงก์เพลย์ลิสต์ YouTube", text: $inputYTPlaylistUrl)
            Button("นำเข้าทั้งหมด") {
                importYouTubePlaylist(url: inputYTPlaylistUrl)
            }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("รองรับเพลย์ลิสต์ YouTube ที่ตั้งเป็นสาธารณะหรือไม่ได้แสดงรายการ")
        }
    }

    // MARK: - Top Segment Bar

    private var librarySegmentHeader: some View {
        VStack(spacing: 10) {
            HStack {
                Text("คลังเพลงของฉัน")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                if activeSegment == .playlists {
                    if !playlistStore.activePlaylist.tracks.isEmpty {
                        Button {
                            withAnimation {
                                editMode = (editMode == .active) ? .inactive : .active
                            }
                        } label: {
                            Text(editMode == .active ? "เสร็จสิ้น" : "จัดเรียง")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(editMode == .active ? crimson : bgChip)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                    playlistOverflowMenu
                }
            }

            HStack(spacing: 6) {
                ForEach(LibrarySegment.allCases) { seg in
                    let selected = activeSegment == seg
                    let badge = segmentBadgeCount(seg)
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            activeSegment = seg
                            if seg != .playlists { editMode = .inactive }
                        }
                        if seg == .downloads {
                            downloadManager.refreshFromDisk()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(seg.title)
                                .font(.system(size: 13, weight: selected ? .bold : .medium))
                            if badge > 0 {
                                Text("\(badge)")
                                    .font(.system(size: 10, weight: .bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(selected ? Color.black.opacity(0.25) : crimsonBg)
                                    .foregroundColor(selected ? .white : crimson)
                                    .clipShape(Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? crimson : bgCard)
                        .foregroundColor(selected ? .white : textMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(selected ? Color.clear : border, lineWidth: 0.8)
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    private func segmentBadgeCount(_ seg: LibrarySegment) -> Int {
        switch seg {
        case .playlists: return 0
        case .downloads: return downloadManager.activeDownloads.count
        case .localFiles: return 0
        }
    }

    private var playlistOverflowMenu: some View {
        Menu {
            if !playlistStore.activePlaylist.tracks.isEmpty {
                Button {
                    player.downloadActivePlaylistAudio()
                } label: {
                    Label("ดาวน์โหลดทั้งเพลย์ลิสต์ (M4A พร้อมปก)", systemImage: "arrow.down.circle.fill")
                }
                Divider()
            }

            Button {
                inputName = playlistStore.activePlaylist.name
                showRenameAlert = true
            } label: {
                Label("เปลี่ยนชื่อเพลย์ลิสต์", systemImage: "pencil")
            }

            Button {
                showJsonImporter = true
            } label: {
                Label("นำเข้าไฟล์สำรอง (JSON)", systemImage: "square.and.arrow.down")
            }

            if let exportUrl = exportFileURL {
                ShareLink(item: exportUrl) {
                    Label("ส่งออกไฟล์สำรอง (JSON)", systemImage: "square.and.arrow.up")
                }
            }

            if playlistStore.playlists.count > 1 {
                Divider()
                Button(role: .destructive) {
                    showDeletePlaylistConfirm = true
                } label: {
                    Label("ลบเพลย์ลิสต์นี้", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 21))
                .foregroundColor(.white.opacity(0.85))
        }
        .accessibilityLabel("เมนูเพลย์ลิสต์")
    }

    // MARK: - Segment 1: Playlists

    private var playlistsSectionView: some View {
        VStack(spacing: 10) {
            if isImportingYT {
                HStack(spacing: 8) {
                    ProgressView().tint(crimson)
                    Text("กำลังดึงรายชื่อเพลงจาก YouTube...")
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

            // Playlist selector chips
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
                                .background(selected ? Color.white : bgChip)
                                .foregroundColor(selected ? .black : .white)
                                .clipShape(Capsule())
                        }
                    }

                    Button {
                        inputName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Label("สร้างใหม่", systemImage: "plus")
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
            .padding(.top, 10)

            // Clean Action Bar: Play All / Shuffle / Repeat / + Add
            HStack(spacing: 8) {
                let trackCount = playlistStore.activePlaylist.tracks.count
                Button {
                    guard trackCount > 0 else { return }
                    let startIdx = settings.shuffleEnabled ? Int.random(in: 0..<trackCount) : 0
                    player.startPlaylistFrom(index: startIdx)
                } label: {
                    Label("เล่นทั้งหมด", systemImage: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 9)
                        .background(crimson)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .disabled(trackCount == 0)
                .opacity(trackCount == 0 ? 0.45 : 1)

                Button {
                    settings.shuffleEnabled.toggle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(settings.shuffleEnabled ? crimsonBg : bgChip)
                        .foregroundColor(settings.shuffleEnabled ? crimson : .white)
                        .clipShape(Circle())
                }
                .accessibilityLabel("สุ่มเพลง")

                Button {
                    settings.repeatPlaylist.toggle()
                } label: {
                    Image(systemName: "repeat")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(settings.repeatPlaylist ? emeraldBg : bgChip)
                        .foregroundColor(settings.repeatPlaylist ? emeraldFg : .white)
                        .clipShape(Circle())
                }
                .accessibilityLabel("เล่นวนซ้ำ")

                Spacer()

                Menu {
                    Button {
                        inputYTPlaylistUrl = ""
                        showImportYTAlert = true
                    } label: {
                        Label("นำเข้าเพลย์ลิสต์ YouTube", systemImage: "tray.and.arrow.down.fill")
                    }
                    Button {
                        inputUrl = ""
                        inputTrackTitle = ""
                        showAddUrlAlert = true
                    } label: {
                        Label("วางลิงก์เพลง", systemImage: "link.badge.plus")
                    }
                } label: {
                    Label("เพิ่มเพลง", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(bgChip)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .disabled(isImportingYT)
            }
            .padding(.horizontal, 14)

            if playlistStore.activePlaylist.tracks.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundColor(textMuted.opacity(0.6))
                    Text("ยังไม่มีเพลงใน \"\(playlistStore.activePlaylist.name)\"")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("แตะปุ่มหัวใจ ♥ ขณะฟังเพลง หรือกด \"+ เพิ่มเพลง\" ด้านบนเพื่อนำเข้าจาก YouTube")
                        .font(.system(size: 12.5))
                        .foregroundColor(textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            } else {
                List {
                    ForEach(Array(playlistStore.activePlaylist.tracks.enumerated()), id: \.element.id) { index, track in
                        let isPlayingThis = player.playlistPlaybackActive && player.currentTrackIndex == index
                        Button {
                            player.startPlaylistFrom(index: index)
                        } label: {
                            HStack(spacing: 12) {
                                if isPlayingThis {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(crimson)
                                        .frame(width: 24, alignment: .center)
                                } else {
                                    Text("\(index + 1)")
                                        .font(.system(size: 13, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundColor(textMuted)
                                        .frame(width: 24, alignment: .center)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(track.title)
                                        .font(.system(size: 14, weight: isPlayingThis ? .semibold : .regular))
                                        .foregroundColor(isPlayingThis ? crimson : .white)
                                        .lineLimit(1)
                                    Text(friendlySourceLabel(for: track.url))
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(isPlayingThis ? crimsonBg.opacity(0.55) : bgCard)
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
        .fileImporter(
            isPresented: $showJsonImporter,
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
                            flashBanner("ไม่พบเพลงใหม่ในไฟล์นี้", isError: true)
                        }
                    }
                }
            case .failure:
                flashBanner("ไม่สามารถเปิดไฟล์สำรองได้", isError: true)
            }
        }
    }

    // MARK: - Segment 2: Offline Downloads (YouTube & Browser)

    private var downloadsSectionView: some View {
        let filteredActive = downloadManager.activeItems(for: downloadFilter)
        let filteredItems = downloadManager.items(for: downloadFilter)

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                downloadSourceChip(
                    source: .youtube,
                    title: "YouTube",
                    count: downloadManager.items(for: .youtube).count,
                    activeCount: downloadManager.activeItems(for: .youtube).count
                )
                downloadSourceChip(
                    source: .browser,
                    title: "จากเว็บ",
                    count: downloadManager.items(for: .browser).count,
                    activeCount: downloadManager.activeItems(for: .browser).count
                )
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let status = downloadManager.lastStatusMessage {
                        let isErr = downloadManager.lastStatusIsError
                        HStack(spacing: 8) {
                            Image(systemName: isErr ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(isErr ? crimson : emeraldFg)
                            Text(status)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white)
                                .lineLimit(2)
                            Spacer()
                            Button {
                                downloadManager.clearStatusMessage()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(textMuted)
                            }
                        }
                        .padding(10)
                        .background((isErr ? crimsonBg : emeraldBg).opacity(0.75))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    if !filteredActive.isEmpty {
                        ForEach(filteredActive) { dl in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(dl.format)
                                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(crimsonBg)
                                        .foregroundColor(crimson)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(dl.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        downloadManager.cancelDownload(id: dl.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(textMuted)
                                    }
                                }
                                ProgressView(value: dl.progress)
                                    .tint(crimson)
                                Text(dl.statusText)
                                    .font(.system(size: 11))
                                    .foregroundColor(textMuted)
                            }
                            .padding(12)
                            .background(bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.8))
                        }
                    }

                    if filteredItems.isEmpty && filteredActive.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 40))
                                .foregroundColor(textMuted.opacity(0.6))
                            Text(downloadFilter == .youtube ? "ยังไม่มีเพลงที่ดาวน์โหลดจาก YouTube" : "ยังไม่มีวิดีโอที่ดาวน์โหลดจากเว็บ")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                            Text(downloadFilter == .youtube
                                 ? "กดปุ่ม ⋯ บนเพลงหน้าแรก หรือกด \"ดาวน์โหลด\" ในหน้าเล่นเพลงเพื่อเก็บไว้ฟังตอนไม่มีเน็ต"
                                 : "เปิดเว็บในแท็บ \"เว็บ\" แล้วกดปุ่มสีแดง \"โหลดวิดีโอ\" มุมขวาล่าง")
                                .font(.system(size: 12))
                                .foregroundColor(textMuted)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        ForEach(filteredItems) { item in
                            let isPlayingThis = (player.currentDownloadedItemId == item.id)
                            HStack(spacing: 10) {
                                Button {
                                    player.playDownloadedItem(item, openPlayer: false)
                                    if item.isVideo {
                                        onOpenFullPlayer?()
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 9)
                                                .fill(item.isVideo ? crimsonBg : emeraldBg)
                                                .frame(width: 42, height: 42)
                                            Image(systemName: isPlayingThis ? "waveform" : (item.isVideo ? "film.fill" : "music.note"))
                                                .font(.system(size: 17, weight: .bold))
                                                .foregroundColor(item.isVideo ? crimson : emeraldFg)
                                        }
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundColor(isPlayingThis ? crimson : .white)
                                                .lineLimit(1)
                                            Text("\(item.format) • \(item.formattedSize) • ฟังออฟไลน์ได้")
                                                .font(.system(size: 11))
                                                .foregroundColor(textMuted)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                }

                                ShareLink(item: downloadManager.fileURL(for: item)) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(width: 34, height: 34)
                                        .background(bgChip)
                                        .foregroundColor(blueFg)
                                        .clipShape(Circle())
                                }

                                Button {
                                    downloadPendingDelete = item
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .frame(width: 34, height: 34)
                                        .background(crimsonBg)
                                        .foregroundColor(crimson)
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel("ลบไฟล์")
                            }
                            .padding(10)
                            .background(bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isPlayingThis ? crimson.opacity(0.6) : border, lineWidth: 0.8))
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .foregroundColor(textMuted)
                        Text("เก็บอยู่ในแอป Files: ใน iPhone ของฉัน → KONG_TUBE → Downloads → \(downloadFilter.folderName)")
                            .font(.system(size: 11))
                            .foregroundColor(textMuted)
                    }
                    .padding(11)
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(14)
            }
        }
    }

    private func downloadSourceChip(source: DownloadSource, title: String, count: Int, activeCount: Int) -> some View {
        let selected = downloadFilter == source
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                downloadFilter = source
            }
        } label: {
            HStack(spacing: 5) {
                Text("\(title) (\(count))")
                    .font(.system(size: 12.5, weight: .semibold))
                if activeCount > 0 {
                    Text("+\(activeCount)")
                        .font(.system(size: 10, weight: .heavy))
                        .padding(.horizontal, 5)
                        .background(crimson)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? Color.white : bgCard)
            .foregroundColor(selected ? .black : textMuted)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : border, lineWidth: 0.8))
        }
    }

    // MARK: - Segment 3: Local Audio Files (Imported from iPhone Files App)

    private var localFilesSectionView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    showAudioImporter = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(emeraldFg)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("เลือกไฟล์เพลงจากเครื่อง iPhone")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                            Text("รองรับ MP3, M4A, FLAC, WAV จากแอป Files")
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(textMuted)
                    }
                    .padding(14)
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(emeraldFg.opacity(0.45), lineWidth: 1))
                }

                if player.localTracks.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "music.note")
                            .font(.system(size: 38))
                            .foregroundColor(textMuted.opacity(0.6))
                        Text("ยังไม่มีไฟล์เพลงที่นำเข้า")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                        Text("แตะปุ่มด้านบนเพื่อเปิดเพลงจากแอป Files บน iPhone มาฟังแบบออฟไลน์")
                            .font(.system(size: 12))
                            .foregroundColor(textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    HStack {
                        Text("ไฟล์เพลงในเครื่อง (\(player.localTracks.count))")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(textMuted)
                        Spacer()
                        Button("ล้างทั้งหมด") {
                            showClearLocalConfirm = true
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(crimson)
                    }

                    VStack(spacing: 8) {
                        ForEach(Array(player.localTracks.enumerated()), id: \.element.id) { idx, track in
                            let active = player.sourceKind == .localFile && player.currentDownloadedItemId == nil && player.currentLocalIndex == idx
                            HStack(spacing: 10) {
                                Button {
                                    player.playLocalTrack(at: idx)
                                } label: {
                                    HStack(spacing: 10) {
                                        if active {
                                            Image(systemName: "waveform")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(emeraldFg)
                                                .frame(width: 24)
                                        } else {
                                            Text("\(idx + 1)")
                                                .font(.system(size: 12, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundColor(textMuted)
                                                .frame(width: 24)
                                        }
                                        Text(track.title)
                                            .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                                            .foregroundColor(active ? emeraldFg : .white)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                }
                                Button {
                                    player.removeLocalTrack(at: idx)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(textMuted)
                                }
                                .accessibilityLabel("ลบเพลงนี้")
                            }
                            .padding(11)
                            .background(active ? emeraldBg.opacity(0.6) : bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? emeraldFg.opacity(0.4) : border, lineWidth: 0.7))
                        }
                    }
                }
            }
            .padding(14)
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [UTType.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                if !urls.isEmpty {
                    player.importAndPlayLocalFiles(urls: urls)
                }
            case .failure(let error):
                player.showToast("เปิดไฟล์ไม่สำเร็จ: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Helpers

    private func friendlySourceLabel(for rawUrl: String) -> String {
        let lower = rawUrl.lowercased()
        if lower.contains("youtube.com") || lower.contains("youtu.be") {
            return "YouTube"
        }
        if lower.contains("soundcloud.com") {
            return "SoundCloud"
        }
        if lower == "litetune://radio" || lower.hasSuffix(".mp3") || lower.hasSuffix(".m3u8") {
            return "วิทยุ / สตรีมเสียง"
        }
        if let host = URL(string: rawUrl)?.host, !host.isEmpty {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return "เพลงที่บันทึกไว้"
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
                    flashBanner("นำเข้าสำเร็จ: \"\(fetched.title)\" (\(tracks.count) เพลง)", isError: false)
                    return
                }
            }

            do {
                let imported = try await YouTubePlaylistImporter.importFromUrl(trimmed)
                isImportingYT = false
                playlistStore.createPlaylist(name: imported.title, tracks: imported.tracks)
                player.resetPlaylistPlaybackState()
                flashBanner("นำเข้าสำเร็จ: \"\(imported.title)\" (\(imported.tracks.count) เพลง)", isError: false)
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
