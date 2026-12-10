import SwiftUI

struct HomeView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var settings: AppSettings

    @State private var searchText = ""
    @State private var activeQuery = ""
    @State private var isSearchMode = false
    @State private var selectedCategory = MusicCategory.presets[0]
    @State private var tracks: [VideoTrack] = []
    @State private var suggestions: [String] = []
    @State private var isLoadingFeed = false
    @State private var errorMsg: String? = nil
    @State private var searchTask: Task<Void, Never>?
    @State private var sugTask: Task<Void, Never>?
    @State private var showClearHistoryConfirm = false
    @FocusState private var searchFocused: Bool

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            categoryBar

            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if !isSearchMode && !library.recentTracks.isEmpty {
                            recentSection
                        }

                        HStack {
                            Text(isSearchMode ? "ผลค้นหา: \"\(activeQuery)\"" : selectedCategory.title)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer()
                            if isLoadingFeed {
                                ProgressView().tint(crimson).scaleEffect(0.8)
                            }
                        }

                        if isLoadingFeed && tracks.isEmpty {
                            VStack(spacing: 10) {
                                ProgressView().tint(crimson).scaleEffect(1.2)
                                Text("กำลังโหลดรายการเพลงจาก YouTube...")
                                    .font(.system(size: 13))
                                    .foregroundColor(textMuted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        } else if let err = errorMsg, tracks.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 32))
                                    .foregroundColor(crimson)
                                Text(err)
                                    .font(.system(size: 13))
                                    .foregroundColor(textMuted)
                                    .multilineTextAlignment(.center)
                                Button("ลองใหม่") {
                                    loadFeed(query: isSearchMode ? activeQuery : selectedCategory.query)
                                }
                                .font(.system(size: 13, weight: .bold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(crimson)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 50)
                        } else {
                            ForEach(tracks) { track in
                                trackRow(track)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable {
                    await fetchFeedAsync(query: isSearchMode ? activeQuery : selectedCategory.query)
                }

                // Autocomplete dropdown
                if searchFocused && !suggestions.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(suggestions.enumerated()), id: \.offset) { _, sug in
                            Button {
                                searchText = sug
                                suggestions = []
                                searchFocused = false
                                submitSearch(sug)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 12))
                                        .foregroundColor(textMuted)
                                    Text(sug)
                                        .font(.system(size: 14))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                            }
                            Divider().background(border)
                        }
                    }
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.6), radius: 12, y: 6)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                }
            }
        }
        .background(bgDark)
        .onAppear {
            if tracks.isEmpty {
                loadFeed(query: selectedCategory.query)
            }
        }
        .confirmationDialog("ล้างประวัติการฟังทั้งหมด?", isPresented: $showClearHistoryConfirm, titleVisibility: .visible) {
            Button("ล้างประวัติ", role: .destructive) { library.clearHistory() }
            Button("ยกเลิก", role: .cancel) {}
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(textMuted)

                TextField("ค้นหาเพลง หรือวางลิงก์ YouTube...", text: $searchText)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onChange(of: searchText) { val in
                        if val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isSearchMode {
                            isSearchMode = false
                            activeQuery = ""
                            suggestions = []
                            loadFeed(query: selectedCategory.query)
                            return
                        }
                        if searchFocused { fetchSuggestions(val) }
                    }
                    .onSubmit {
                        suggestions = []
                        searchFocused = false
                        submitSearch(searchText)
                    }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        suggestions = []
                        if isSearchMode {
                            isSearchMode = false
                            loadFeed(query: selectedCategory.query)
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(textMuted)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(bgChip)
            .clipShape(Capsule())

            if searchFocused || !searchText.isEmpty {
                Button("ค้นหา") {
                    suggestions = []
                    searchFocused = false
                    submitSearch(searchText)
                }
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(crimson)
                .foregroundColor(.white)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(MusicCategory.presets) { cat in
                    let active = !isSearchMode && selectedCategory.id == cat.id
                    Button {
                        selectedCategory = cat
                        isSearchMode = false
                        searchText = ""
                        suggestions = []
                        searchFocused = false
                        loadFeed(query: cat.query)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: cat.icon).font(.system(size: 11, weight: .semibold))
                            Text(cat.title).font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(active ? Color.white : bgChip)
                        .foregroundColor(active ? .black : .white)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("ฟังล่าสุด", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("ล้างประวัติ") { showClearHistoryConfirm = true }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(textMuted)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(library.recentTracks.prefix(12)) { item in
                        Button {
                            player.playTrack(item, openSheet: !settings.audioOnlyMode)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Rectangle().fill(bgChip)
                                    }
                                }
                                .frame(width: 138, height: 78)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(player.currentTrack?.id == item.id ? crimson : Color.clear, lineWidth: 2)
                                )
                                Text(item.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(player.currentTrack?.id == item.id ? crimson : .white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 138, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private func trackRow(_ track: VideoTrack) -> some View {
        let isCurrent = !track.isPlaylist && player.currentTrack?.id == track.id
        return HStack(spacing: 10) {
            Button {
                player.playTrack(track, openSheet: !settings.audioOnlyMode)
            } label: {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        AsyncImage(url: URL(string: track.thumbnailUrl)) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                ZStack {
                                    Rectangle().fill(bgChip)
                                    Image(systemName: track.isPlaylist ? "music.note.list" : "music.note")
                                        .foregroundColor(textMuted.opacity(0.5))
                                }
                            }
                        }
                        .frame(width: 120, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        if !track.durationText.isEmpty {
                            Text(track.durationText)
                                .font(.system(size: 9.5, weight: .bold))
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(track.isLive ? crimson : Color.black.opacity(0.82))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(4)
                        }
                    }
                    .frame(width: 120, height: 68)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(isCurrent ? crimson : .white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if !track.channel.isEmpty {
                            Text(track.channel)
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !track.isPlaylist {
                Menu {
                    Button { player.playTrack(track, openSheet: true) } label: {
                        Label("เล่นทันที", systemImage: "play.fill")
                    }
                    Button { player.enqueueNext(track) } label: {
                        Label("เล่นเป็นเพลงถัดไป", systemImage: "text.insert")
                    }
                    Button {
                        let saved = library.toggleSaveTrack(track)
                        player.showToast(saved ? "บันทึกเข้า \"\(library.activePlaylist.name)\" แล้ว" : "นำออกจากเพลย์ลิสต์แล้ว")
                    } label: {
                        Label(library.isSaved(track.id) ? "นำออกจากเพลย์ลิสต์" : "บันทึกเข้าเพลย์ลิสต์", systemImage: "heart.fill")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textMuted)
                        .frame(width: 34, height: 42)
                }
            }
        }
        .padding(8)
        .background(isCurrent ? crimsonBg.opacity(0.45) : bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(isCurrent ? crimson.opacity(0.55) : border.opacity(0.45), lineWidth: 0.8)
        )
    }

    private func submitSearch(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let lower = trimmed.lowercased()
        if lower.contains("youtube.com/") || lower.contains("youtu.be/") {
            if let pid = YouTubeSearchService.extractPlaylistId(from: trimmed) {
                let vid = YouTubeSearchService.extractVideoId(from: trimmed)
                player.playYouTubePlaylist(playlistId: pid, startVideoId: vid, openSheet: true)
                return
            }
            if let vid = YouTubeSearchService.extractVideoId(from: trimmed) {
                player.playTrack(VideoTrack(id: vid, title: "YouTube Video", channel: "YouTube"), openSheet: true)
                return
            }
        }
        isSearchMode = true
        activeQuery = trimmed
        loadFeed(query: trimmed)
    }

    private func fetchSuggestions(_ text: String) {
        sugTask?.cancel()
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { suggestions = []; return }
        sugTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let list = await YouTubeSearchService.fetchSuggestions(query: q)
            await MainActor.run {
                if self.searchFocused { self.suggestions = list }
            }
        }
    }

    private func loadFeed(query: String) {
        searchTask?.cancel()
        searchTask = Task { await fetchFeedAsync(query: query) }
    }

    private func fetchFeedAsync(query: String) async {
        isLoadingFeed = true
        errorMsg = nil
        do {
            let res = try await YouTubeSearchService.search(query: query)
            guard !Task.isCancelled else { return }
            tracks = res
        } catch {
            guard !Task.isCancelled else { return }
            errorMsg = "ไม่สามารถโหลดข้อมูลจาก YouTube ได้ โปรดตรวจสอบอินเทอร์เน็ต"
        }
        isLoadingFeed = false
    }
}
