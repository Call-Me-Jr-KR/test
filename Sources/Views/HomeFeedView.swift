import SwiftUI

struct HomeFeedView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject var settings: AppSettings

    @State private var searchText: String = ""
    @State private var activeSearchQuery: String = ""
    @State private var selectedCategory: MusicCategory = MusicCategory.presets[0]
    @State private var isSearchMode: Bool = false
    @State private var videos: [YouTubeVideoItem] = []
    @State private var suggestions: [String] = []
    @State private var isLoadingFeed: Bool = false
    @State private var errorMessage: String? = nil
    @State private var feedRequestId: UUID = UUID()
    @State private var suggestionTask: Task<Void, Never>? = nil
    @State private var searchTask: Task<Void, Never>? = nil
    @State private var showClearHistoryConfirm: Bool = false
    @FocusState private var searchFocused: Bool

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
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    var body: some View {
        VStack(spacing: 0) {
            searchBarSection
            categoryChipsBar

            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if !isSearchMode && !historyStore.recentVideos.isEmpty {
                            recentHistorySection
                        }

                        feedHeaderRow

                        if isLoadingFeed && videos.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .tint(crimson)
                                    .scaleEffect(1.2)
                                Text("กำลังดึงรายการวิดีโอจาก YouTube...")
                                    .font(.system(size: 13))
                                    .foregroundColor(textMuted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        } else if let err = errorMessage, videos.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 32))
                                    .foregroundColor(crimson)
                                Text(err)
                                    .font(.system(size: 13))
                                    .foregroundColor(textMuted)
                                    .multilineTextAlignment(.center)
                                Button("ลองใหม่อีกครั้ง") {
                                    let q = (isSearchMode && !activeSearchQuery.isEmpty) ? activeSearchQuery : selectedCategory.query
                                    loadFeed(query: q)
                                }
                                .font(.system(size: 13, weight: .bold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(crimson)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 50)
                        } else if videos.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 32))
                                    .foregroundColor(textMuted)
                                Text("ไม่พบวิดีโอที่ค้นหา")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(textMuted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        } else {
                            ForEach(videos) { video in
                                videoRowCard(video)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable {
                    searchTask?.cancel()
                    let q = (isSearchMode && !activeSearchQuery.isEmpty) ? activeSearchQuery : selectedCategory.query
                    await loadFeedAsync(query: q)
                }

                // Live Autocomplete Suggestions Dropdown
                if searchFocused && !suggestions.isEmpty {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(suggestions.enumerated()), id: \.offset) { _, sug in
                                Button {
                                    suggestionTask?.cancel()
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
                                        Image(systemName: "arrow.up.left")
                                            .font(.system(size: 11))
                                            .foregroundColor(textMuted)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                }
                                Divider().background(border)
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                }
            }
        }
        .background(bgDark)
        .onAppear {
            if videos.isEmpty {
                loadFeed(query: selectedCategory.query)
            }
        }
        .onDisappear {
            suggestionTask?.cancel()
            searchTask?.cancel()
        }
        .confirmationDialog("ล้างประวัติการฟังทั้งหมด?", isPresented: $showClearHistoryConfirm, titleVisibility: .visible) {
            Button("ล้างประวัติทั้งหมด", role: .destructive) {
                historyStore.clear()
            }
            Button("ยกเลิก", role: .cancel) {}
        }
    }

    // MARK: - Search Bar

    private var searchBarSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(textMuted)

                TextField("ค้นหาเพลง วิดีโอ หรือวางลิงก์ YouTube...", text: $searchText)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .keyboardType(.webSearch)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onChange(of: searchText) { newValue in
                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isSearchMode {
                            isSearchMode = false
                            activeSearchQuery = ""
                            suggestions = []
                            loadFeed(query: selectedCategory.query)
                            return
                        }
                        if searchFocused {
                            fetchSuggestionsDebounced(newValue)
                        }
                    }
                    .onSubmit {
                        suggestionTask?.cancel()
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
                            .font(.system(size: 15))
                            .foregroundColor(textMuted)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(bgChip)
            .clipShape(Capsule())

            if searchFocused || !searchText.isEmpty {
                Button {
                    suggestions = []
                    searchFocused = false
                    submitSearch(searchText)
                } label: {
                    Text("ค้นหา")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(crimson)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(bgDark)
    }

    // MARK: - Curated Music Category Chips

    private var categoryChipsBar: some View {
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
                            Image(systemName: cat.icon)
                                .font(.system(size: 11, weight: .semibold))
                            Text(cat.title)
                                .font(.system(size: 12, weight: .semibold))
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
            .padding(.vertical, 6)
        }
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - Recent History Horizontal Carousel

    private var recentHistorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("ฟังล่าสุด", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("ล้างประวัติ") {
                    showClearHistoryConfirm = true
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(textMuted)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(historyStore.recentVideos.prefix(12)) { item in
                        Button {
                            player.playVideo(item, openPlayer: !settings.audioOnlyEco)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                ZStack(alignment: .bottomTrailing) {
                                    AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image.resizable().scaledToFill()
                                        default:
                                            Rectangle().fill(bgChip)
                                        }
                                    }
                                    .frame(width: 144, height: 82)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9)
                                            .stroke(player.currentVideo?.id == item.id ? crimson : Color.clear, lineWidth: 2)
                                    )

                                    if !item.durationText.isEmpty {
                                        Text(item.durationText)
                                            .font(.system(size: 9.5, weight: .bold))
                                            .monospacedDigit()
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(item.isLive ? crimson : Color.black.opacity(0.8))
                                            .foregroundColor(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                            .padding(4)
                                    }
                                }

                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(player.currentVideo?.id == item.id ? crimson : .white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                if !item.channel.isEmpty {
                                    Text(item.channel)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 144, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Feed Header

    private var feedHeaderRow: some View {
        HStack {
            Text(isSearchMode ? "ผลการค้นหา: \"\(activeSearchQuery)\"" : selectedCategory.title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer()
            if isLoadingFeed {
                ProgressView()
                    .tint(crimson)
                    .scaleEffect(0.8)
            } else {
                Text("\(videos.count) รายการ")
                    .font(.system(size: 11))
                    .foregroundColor(textMuted)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Native Video Row Card

    private func videoRowCard(_ video: YouTubeVideoItem) -> some View {
        let isCurrent = !video.isPlaylist && player.currentVideo?.id == video.id
        return HStack(spacing: 11) {
            Button {
                if let pid = video.playlistId, !pid.isEmpty {
                    player.playYouTubePlaylist(playlistId: pid, title: video.title, openPlayer: true)
                } else {
                    player.playVideo(video, openPlayer: !settings.audioOnlyEco)
                }
            } label: {
                HStack(spacing: 11) {
                    ZStack(alignment: .bottomTrailing) {
                        AsyncImage(url: URL(string: video.thumbnailUrl)) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                ZStack {
                                    Rectangle().fill(bgChip)
                                    Image(systemName: video.isPlaylist ? "music.note.list" : "play.rectangle.fill")
                                        .foregroundColor(textMuted.opacity(0.45))
                                }
                            }
                        }
                        .frame(width: 128, height: 74)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(isCurrent ? crimson : (video.isPlaylist ? Color.purple.opacity(0.6) : Color.clear), lineWidth: 1.8)
                        )

                        if video.isPlaylist {
                            HStack(spacing: 3) {
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("PLAYLIST")
                                    .font(.system(size: 8.5, weight: .heavy))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.purple.opacity(0.92))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(5)
                        } else if isCurrent {
                            HStack(spacing: 3) {
                                Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text(player.isPlaying ? "กำลังเล่น" : "พักไว้")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(5)
                        }

                        if !video.durationText.isEmpty {
                            Text(video.durationText)
                                .font(.system(size: 10, weight: .bold))
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(video.isLive ? crimson : Color.black.opacity(0.82))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(5)
                        }
                    }
                    .frame(width: 128, height: 74)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(isCurrent ? crimson : .white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if !video.channel.isEmpty {
                            Text(video.channel)
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                        }

                        if !video.viewCountText.isEmpty {
                            Text(video.viewCountText)
                                .font(.system(size: 10.5))
                                .foregroundColor(video.isPlaylist ? Color.purple.opacity(0.9) : textMuted.opacity(0.8))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // Quick Save + Queue Menu
            Menu {
                if let pid = video.playlistId, !pid.isEmpty {
                    Button {
                        player.playYouTubePlaylist(playlistId: pid, title: video.title, openPlayer: true)
                    } label: {
                        Label("เล่นทั้งเพลย์ลิสต์", systemImage: "play.fill")
                    }

                    Button {
                        player.saveYouTubePlaylistToLibrary(playlistId: pid, fallbackTitle: video.title)
                    } label: {
                        Label("บันทึกเข้าคลังเพลง", systemImage: "tray.and.arrow.down.fill")
                    }
                } else {
                    Button {
                        player.playVideo(video, openPlayer: true)
                    } label: {
                        Label("เล่นทันที", systemImage: "play.fill")
                    }

                    Button {
                        player.enqueueNext(video)
                    } label: {
                        Label("เล่นเป็นเพลงถัดไป", systemImage: "text.insert")
                    }

                    Button {
                        player.saveVideoToActivePlaylist(video)
                    } label: {
                        Label("บันทึกเข้าเพลย์ลิสต์", systemImage: "heart.fill")
                    }

                    Divider()

                    Button {
                        player.downloadVideoAudio(video)
                    } label: {
                        Label("ดาวน์โหลดเฉพาะเสียง (M4A)", systemImage: "arrow.down.circle")
                    }

                    Button {
                        player.downloadVideoMP4(video)
                    } label: {
                        Label("ดาวน์โหลดวิดีโอ (MP4)", systemImage: "film")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(textMuted)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("ตัวเลือกวิดีโอ")
        }
        .padding(8)
        .background(isCurrent ? crimsonBg.opacity(0.45) : bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isCurrent ? crimson.opacity(0.5) : (video.isPlaylist ? Color.purple.opacity(0.35) : border.opacity(0.5)), lineWidth: 0.8)
        )
    }

    // MARK: - Actions

    private func submitSearch(_ raw: String) {
        suggestionTask?.cancel()
        suggestions = []
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isSearchMode = false
            activeSearchQuery = ""
            loadFeed(query: selectedCategory.query)
            return
        }

        let lower = trimmed.lowercased()
        let looksLikeURL = lower.hasPrefix("http://") || lower.hasPrefix("https://") ||
            lower.contains("youtube.com/") || lower.contains("youtu.be/")

        // Only parse as direct YouTube URL/playlist when input actually looks like a URL
        // (prevents 11-letter words like "imagination" or "taylorswift" from hijacking search!)
        if looksLikeURL {
            if let playlistId = YouTubeNativeService.extractPlaylistId(from: trimmed) {
                let startVid = YouTubeNativeService.extractVideoId(from: trimmed)
                player.playYouTubePlaylist(playlistId: playlistId, startVideoId: startVid, openPlayer: true)
                return
            }
            if let videoId = YouTubeNativeService.extractVideoId(from: trimmed) {
                let item = YouTubeVideoItem(id: videoId, title: "YouTube Video", channel: "YouTube")
                player.playVideo(item, openPlayer: true)
                return
            }
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                player.playUrl(trimmed)
                return
            }
        }

        isSearchMode = true
        activeSearchQuery = trimmed
        loadFeed(query: trimmed)
    }

    private func fetchSuggestionsDebounced(_ text: String) {
        suggestionTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, !trimmed.lowercased().hasPrefix("http") else {
            suggestions = []
            return
        }
        suggestionTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let list = await YouTubeNativeService.fetchSuggestions(query: trimmed)
            guard !Task.isCancelled else { return }
            var unique: [String] = []
            for s in list where !unique.contains(s) { unique.append(s) }
            await MainActor.run {
                if self.searchFocused && self.searchText.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed {
                    self.suggestions = unique
                }
            }
        }
    }

    private func loadFeed(query: String) {
        searchTask?.cancel()
        searchTask = Task {
            await loadFeedAsync(query: query)
        }
    }

    private func loadFeedAsync(query: String) async {
        let reqId = UUID()
        feedRequestId = reqId
        isLoadingFeed = true
        errorMessage = nil
        defer {
            if feedRequestId == reqId {
                isLoadingFeed = false
            }
        }
        do {
            let items = try await YouTubeNativeService.search(
                query: query,
                hideShorts: settings.hideYouTubeShorts
            )
            guard !Task.isCancelled, feedRequestId == reqId else { return }
            videos = items
        } catch {
            guard !Task.isCancelled, feedRequestId == reqId else { return }
            errorMessage = error.localizedDescription
        }
    }
}
