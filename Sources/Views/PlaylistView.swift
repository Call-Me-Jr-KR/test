import SwiftUI

struct PlaylistView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore

    @State private var showNewAlert = false
    @State private var showRenameAlert = false
    @State private var showImportAlert = false
    @State private var showDeleteConfirm = false
    @State private var inputText = ""
    @State private var isImporting = false

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            // Playlist chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(library.playlists) { pl in
                        let selected = pl.id == library.activePlaylistId
                        Button { library.selectPlaylist(pl.id) } label: {
                            Text("\(pl.name) (\(pl.tracks.count))")
                                .font(.system(size: 12.5, weight: selected ? .bold : .medium))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(selected ? crimson : bgChip)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                    Button {
                        inputText = ""
                        showNewAlert = true
                    } label: {
                        Label("สร้างใหม่", systemImage: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(bgCard)
                            .foregroundColor(textMuted)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(border, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            if isImporting {
                HStack(spacing: 8) {
                    ProgressView().tint(crimson)
                    Text("กำลังนำเข้าเพลย์ลิสต์ YouTube...")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white)
                }
                .padding(.vertical, 8)
            }

            let tracks = library.activePlaylist.tracks
            if tracks.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundColor(textMuted.opacity(0.6))
                    Text("ยังไม่มีเพลงในเพลย์ลิสต์นี้")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("กดปุ่มหัวใจในหน้าเล่นเพลง หรือแตะนำเข้าลิงก์เพลย์ลิสต์ YouTube")
                        .font(.system(size: 12.5))
                        .foregroundColor(textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Button {
                        inputText = ""
                        showImportAlert = true
                    } label: {
                        Label("นำเข้าจากลิงก์ YouTube", systemImage: "link.badge.plus")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        player.playPlaylist(library.activePlaylist, startingAt: 0)
                    } label: {
                        Label("เล่นทั้งหมด", systemImage: "play.fill")
                            .font(.system(size: 13.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Button {
                        player.settings.shuffleEnabled = true
                        let startIdx = Int.random(in: 0..<tracks.count)
                        player.playPlaylist(library.activePlaylist, startingAt: startIdx)
                    } label: {
                        Label("สุ่มเล่น", systemImage: "shuffle")
                            .font(.system(size: 13.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

                List {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, item in
                        let isCur = player.currentTrack?.id == item.id
                        Button {
                            player.playPlaylist(library.activePlaylist, startingAt: idx)
                        } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Rectangle().fill(bgChip)
                                    }
                                }
                                .frame(width: 60, height: 38)
                                .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(isCur ? crimson : .white)
                                        .lineLimit(1)
                                    Text(item.channel.isEmpty ? "YouTube" : item.channel)
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                        .listRowBackground(bgDark)
                    }
                    .onDelete { library.removeTracks(at: $0) }
                    .onMove { library.moveTracks(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(bgDark)
        .alert("สร้างเพลย์ลิสต์ใหม่", isPresented: $showNewAlert) {
            TextField("ชื่อเพลย์ลิสต์ (เช่น เพลงขับรถ)", text: $inputText)
            Button("สร้าง") { library.createPlaylist(name: inputText) }
            Button("ยกเลิก", role: .cancel) {}
        }
        .alert("เปลี่ยนชื่อเพลย์ลิสต์", isPresented: $showRenameAlert) {
            TextField("ชื่อใหม่", text: $inputText)
            Button("บันทึก") { library.renameActivePlaylist(to: inputText) }
            Button("ยกเลิก", role: .cancel) {}
        }
        .alert("นำเข้าเพลย์ลิสต์ YouTube", isPresented: $showImportAlert) {
            TextField("วางลิงก์เพลย์ลิสต์ YouTube", text: $inputText)
            Button("นำเข้า") { importYTPlaylist(inputText) }
            Button("ยกเลิก", role: .cancel) {}
        }
        .confirmationDialog("ลบเพลย์ลิสต์ \"\(library.activePlaylist.name)\"?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("ลบเพลย์ลิสต์", role: .destructive) { library.deleteActivePlaylist() }
            Button("ยกเลิก", role: .cancel) {}
        }
    }

    private var headerBar: some View {
        HStack {
            Text("เพลย์ลิสต์ของฉัน")
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(.white)
            Spacer()
            Menu {
                Button {
                    inputText = ""
                    showImportAlert = true
                } label: {
                    Label("นำเข้าลิงก์เพลย์ลิสต์ YouTube", systemImage: "link.badge.plus")
                }
                Button {
                    inputText = library.activePlaylist.name
                    showRenameAlert = true
                } label: {
                    Label("เปลี่ยนชื่อเพลย์ลิสต์", systemImage: "pencil")
                }
                if library.playlists.count > 1 {
                    Divider()
                    Button(role: .destructive) { showDeleteConfirm = true } label: {
                        Label("ลบเพลย์ลิสต์นี้", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func importYTPlaylist(_ rawUrl: String) {
        guard let pid = YouTubeSearchService.extractPlaylistId(from: rawUrl) else {
            player.showToast("ลิงก์เพลย์ลิสต์ไม่ถูกต้อง")
            return
        }
        isImporting = true
        Task {
            let fetched = await YouTubeSearchService.fetchPlaylistTracks(playlistId: pid)
            await MainActor.run {
                isImporting = false
                if fetched.tracks.isEmpty {
                    player.showToast("ดึงเพลงไม่สำเร็จ (อาจตั้งเป็น Private)")
                } else {
                    library.createPlaylist(name: fetched.title, tracks: fetched.tracks)
                    player.showToast("นำเข้า \"\(fetched.title)\" (\(fetched.tracks.count) เพลง) แล้ว!")
                }
            }
        }
    }
}
