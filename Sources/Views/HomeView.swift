import SwiftUI

struct HomeView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var library: LibraryStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var auth: YouTubeAuthService

    @State private var searchText = ""
    @State private var activeQuery = ""
    @State private var isSearchMode = false
    @State private var selectedCategory = MusicCategory.forYouCategory
    @State private var tracks: [VideoTrack] = []
    @State private var suggestions: [String] = []
    @State private var isLoadingFeed = false
    @State private var errorMsg: String? = nil
    @State private var searchTask: Task<Void, Never>?
    @State private var sugTask: Task<Void, Never>?
    @State private var showClearHistoryConfirm = false
    @State private var hideLoginPromo = false
    @FocusState private var searchFocused: Bool

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 20/255, green: 52/255, blue: 32/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            categoryBar

            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if !isSearchMode && !auth.isSignedIn && !hideLoginPromo && selectedCategory.source == .forYou {
                            loginPromoCard
                        }

                        if !isSearchMode && !library.recentTracks.isEmpty {
                            recentSection
                        }

                        HStack(spacing: 6) {
                            Text(feedSectionTitle)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            if !isSearchMode && auth.isSignedIn && isPersonalizedCategory(selectedCategory) {
                                Text("YouTube ของคุณ")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(emeraldBg)
                                    .foregroundColor(emeraldFg)
                                    .clipShape(Capsule())
                            }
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
                        } else if !isSearchMode && !auth.isSignedIn && tracks.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "person.crop.circle.badge.checkmark")
                                    .font(.system(size: 40))
                                    .foregroundColor(crimson)
                                Text("เข้าสู่ระบบบัญชี YouTube ของคุณ")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                Text("ดึงหน้าสำหรับคุณ ช่องที่ติดตาม เพลย์ลิสต์ ที่ถูกใจ ประวัติ และดูภายหลัง จากบัญชี YouTube ของคุณโดยตรง")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(textMuted)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 28)
                                Button("เข้าสู่ระบบด้วยบัญชี Google") {
                                    auth.showLoginSheet = true
                                }
                                .font(.system(size: 13.5, weight: .bold))
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(crimson)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 52)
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
                                    reloadCurrentFeed()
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
                    await fetchCurrentFeedAsync()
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
                reloadCurrentFeed()
            }
        }
        .onChange(of: auth.isSignedIn) { signedIn in
            if signedIn {
                isSearchMode = false
                reloadCurrentFeed()
            } else {
                if selectedCategory.source != .forYou {
                    selectedCategory = MusicCategory.forYouCategory
                }
                reloadCurrentFeed()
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
                            reloadCurrentFeed()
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
                            reloadCurrentFeed()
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
        let items = MusicCategory.categories(signedIn: auth.isSignedIn)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(items) { cat in
                    let active = !isSearchMode && selectedCategory.id == cat.id
                    Button {
                        selectedCategory = cat
                        isSearchMode = false
                        searchText = ""
                        suggestions = []
                        searchFocused = false
                        reloadCurrentFeed()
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

    private var loginPromoCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 24))
                .foregroundColor(crimson)
            VStack(alignment: .leading, spacing: 2) {
                Text("ซิงค์เพลงที่ฟังประจำจาก YouTube")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Text("เข้าสู่ระบบบัญชี Google เพื่อดึงหน้าแรก ประวัติ และเพลย์ลิสต์ของคุณ")
                    .font(.system(size: 11))
                    .foregroundColor(textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("เข้าสู่ระบบ") {
                auth.showLoginSheet = true
            }
            .font(.system(size: 11.5, weight: .bold))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(crimson)
            .foregroundColor(.white)
            .clipShape(Capsule())

            Button { hideLoginPromo = true } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(textMuted)
                    .padding(4)
            }
        }
        .padding(11)
        .background(bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(crimson.opacity(0.4), lineWidth: 0.9))
    }

    private var feedSectionTitle: String {
        if isSearchMode { return "ผลค้นหา: \"\(activeQuery)\"" }
        return selectedCategory.title
    }

    private func isPersonalizedCategory(_ cat: MusicCategory) -> Bool {
        true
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
        reloadCurrentFeed()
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

    private func reloadCurrentFeed() {
        searchTask?.cancel()
        searchTask = Task { await fetchCurrentFeedAsync() }
    }

    private func fetchCurrentFeedAsync() async {
        isLoadingFeed = true
        errorMsg = nil
        do {
            let res: [VideoTrack]
            if isSearchMode {
                res = try await YouTubeSearchService.search(query: activeQuery)
            } else {
                switch selectedCategory.source {
                case .forYou:
                    if auth.isSignedIn {
                        let feed = try await YouTubeSearchService.fetchBrowseFeed(browseId: "FEwhat_to_watch")
                        res = feed.isEmpty
                            ? await YouTubeSearchService.fetchLocalPersonalizedFeed(recentTracks: library.recentTracks)
                            : feed
                    } else {
                        res = await YouTubeSearchService.fetchLocalPersonalizedFeed(recentTracks: library.recentTracks)
                    }
                case .ytSubscriptions:
                    res = auth.isSignedIn ? try await YouTubeSearchService.fetchBrowseFeed(browseId: "FEsubscriptions") : []
                case .ytLibrary:
                    res = auth.isSignedIn ? try await YouTubeSearchService.fetchBrowseFeed(browseId: "FElibrary") : []
                case .ytLiked:
                    res = auth.isSignedIn ? try await YouTubeSearchService.fetchBrowseFeed(browseId: "VLLL") : []
                case .ytHistory:
                    res = auth.isSignedIn ? try await YouTubeSearchService.fetchBrowseFeed(browseId: "FEhistory") : []
                case .ytWatchLater:
                    res = auth.isSignedIn ? try await YouTubeSearchService.fetchBrowseFeed(browseId: "VLWL") : []
                }
            }
            guard !Task.isCancelled else { return }
            tracks = res
            if res.isEmpty && auth.isSignedIn && isPersonalizedCategory(selectedCategory) {
                errorMsg = "ยังไม่พบรายการในหมวดนี้ ลองรีเฟรชหรือเข้าสู่ระบบใหม่อีกครั้ง"
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMsg = "ไม่สามารถโหลดข้อมูลจาก YouTube ได้ โปรดตรวจสอบอินเทอร์เน็ต"
        }
        isLoadingFeed = false
    }
}
