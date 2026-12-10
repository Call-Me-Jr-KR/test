import Foundation
import SwiftUI

// MARK: - Video / Track Model

struct VideoTrack: Identifiable, Codable, Equatable {
    let id: String // 11-char YouTube videoId, or "pl_<playlistId>" for playlist cards
    let title: String
    let channel: String
    let durationText: String
    let isLive: Bool
    let thumbnailUrl: String
    var playlistId: String? = nil

    var isPlaylist: Bool {
        if let pid = playlistId, !pid.isEmpty { return true }
        return false
    }

    var watchUrl: String {
        if let pid = playlistId, !pid.isEmpty {
            return "https://m.youtube.com/playlist?list=\(pid)"
        }
        return "https://m.youtube.com/watch?v=\(id)"
    }

    init(
        id: String,
        title: String,
        channel: String = "",
        durationText: String = "",
        isLive: Bool = false,
        thumbnailUrl: String? = nil,
        playlistId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.channel = channel
        self.durationText = durationText
        self.isLive = isLive
        let fallback = (playlistId != nil || id.hasPrefix("pl_")) ? "" : "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
        self.thumbnailUrl = thumbnailUrl ?? fallback
        self.playlistId = playlistId
    }
}

struct MusicCategory: Identifiable, Equatable {
    enum FeedSource: Equatable {
        case forYou
        case ytHistory
        case ytLiked
        case ytLibrary
        case search(String)
    }

    let id: String
    let title: String
    let icon: String
    let source: FeedSource

    static let forYouCategory = MusicCategory(id: "for_you", title: "สำหรับคุณ", icon: "sparkles", source: .forYou)
    static let ytHistoryCategory = MusicCategory(id: "yt_history", title: "ประวัติ YouTube", icon: "clock.arrow.circlepath", source: .ytHistory)
    static let ytLikedCategory = MusicCategory(id: "yt_liked", title: "ที่ถูกใจ", icon: "heart.fill", source: .ytLiked)
    static let ytLibraryCategory = MusicCategory(id: "yt_library", title: "เพลย์ลิสต์ YouTube", icon: "music.note.list", source: .ytLibrary)

    static func categories(signedIn: Bool) -> [MusicCategory] {
        var list: [MusicCategory] = [forYouCategory]
        if signedIn {
            list.append(contentsOf: [ytHistoryCategory, ytLikedCategory, ytLibraryCategory])
        }
        list.append(contentsOf: presets)
        return list
    }

    static var presets: [MusicCategory] {
        let year = Calendar.current.component(.year, from: Date())
        return [
            MusicCategory(id: "thai", title: "เพลงไทยฮิต", icon: "flame.fill", source: .search("เพลงไทย ฮิต ใหม่ล่าสุด \(year)")),
            MusicCategory(id: "pop", title: "สากลฮิต", icon: "globe", source: .search("top pop hits music \(year)")),
            MusicCategory(id: "lofi", title: "Lo-Fi / ชิล", icon: "headphones", source: .search("lofi hip hop chill beats")),
            MusicCategory(id: "kpop", title: "K-Pop", icon: "music.note", source: .search("kpop hits playlist \(year)")),
            MusicCategory(id: "hiphop", title: "Hip-Hop", icon: "music.mic", source: .search("thai hip hop rap music")),
            MusicCategory(id: "edm", title: "EDM / ขับรถ", icon: "car.fill", source: .search("edm car music bass boosted mix"))
        ]
    }
}

struct UserPlaylist: Identifiable, Codable, Equatable {
    var id: String = String(UUID().uuidString.prefix(8))
    var name: String
    var tracks: [VideoTrack] = []
}

enum RepeatMode: String, Codable, Equatable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var thaiLabel: String {
        switch self {
        case .off: return "ปิดการเล่นซ้ำ"
        case .all: return "เล่นซ้ำทั้งลิสต์"
        case .one: return "เล่นซ้ำเพลงนี้เพลงเดียว"
        }
    }
}

// MARK: - App Settings

@MainActor
final class AppSettings: ObservableObject {
    @Published var audioOnlyMode: Bool {
        didSet { UserDefaults.standard.set(audioOnlyMode, forKey: "kt3_audioOnly") }
    }
    @Published var shuffleEnabled: Bool {
        didSet { UserDefaults.standard.set(shuffleEnabled, forKey: "kt3_shuffle") }
    }
    @Published var repeatMode: RepeatMode {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "kt3_repeatMode") }
    }
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "kt3_speed") }
    }
    @Published var sponsorBlockEnabled: Bool {
        didSet { UserDefaults.standard.set(sponsorBlockEnabled, forKey: "kt3_sponsorBlock") }
    }
    @Published var preventScreenSleep: Bool {
        didSet {
            UserDefaults.standard.set(preventScreenSleep, forKey: "kt3_keepAwake")
            UIApplication.shared.isIdleTimerDisabled = preventScreenSleep
        }
    }

    init() {
        let d = UserDefaults.standard
        self.audioOnlyMode = d.object(forKey: "kt3_audioOnly") as? Bool ?? false
        self.shuffleEnabled = d.object(forKey: "kt3_shuffle") as? Bool ?? false
        self.repeatMode = RepeatMode(rawValue: d.string(forKey: "kt3_repeatMode") ?? "all") ?? .all
        let spd = d.double(forKey: "kt3_speed")
        self.playbackSpeed = (spd >= 0.5 && spd <= 2.0) ? spd : 1.0
        self.sponsorBlockEnabled = d.object(forKey: "kt3_sponsorBlock") as? Bool ?? true
        self.preventScreenSleep = d.object(forKey: "kt3_keepAwake") as? Bool ?? false
        UIApplication.shared.isIdleTimerDisabled = self.preventScreenSleep
    }
}

// MARK: - Library Store (Playlists + Recent History)

@MainActor
final class LibraryStore: ObservableObject {
    @Published var playlists: [UserPlaylist] = []
    @Published var activePlaylistId: String = ""
    @Published var recentTracks: [VideoTrack] = []

    private let playlistsURL: URL
    private let historyURL: URL
    private let ioQueue = DispatchQueue(label: "com.kongtube.library.io", qos: .utility)

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("KONG_TUBE_V3", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.playlistsURL = dir.appendingPathComponent("playlists.json")
        self.historyURL = dir.appendingPathComponent("history.json")
        load()
    }

    var activePlaylist: UserPlaylist {
        playlists.first(where: { $0.id == activePlaylistId })
            ?? playlists.first
            ?? UserPlaylist(name: "เพลงโปรด")
    }

    private var activeIndex: Int {
        playlists.firstIndex(where: { $0.id == activePlaylistId }) ?? 0
    }

    private func load() {
        if let data = try? Data(contentsOf: playlistsURL),
           let decoded = try? JSONDecoder().decode([UserPlaylist].self, from: data),
           !decoded.isEmpty {
            playlists = decoded
        } else {
            playlists = [UserPlaylist(name: "เพลงโปรด")]
            savePlaylists()
        }

        let savedId = UserDefaults.standard.string(forKey: "kt3_activePlaylistId") ?? ""
        activePlaylistId = playlists.contains(where: { $0.id == savedId })
            ? savedId
            : (playlists.first?.id ?? "")

        if let data = try? Data(contentsOf: historyURL),
           let decoded = try? JSONDecoder().decode([VideoTrack].self, from: data) {
            recentTracks = decoded
        }
    }

    private func savePlaylists() {
        UserDefaults.standard.set(activePlaylistId, forKey: "kt3_activePlaylistId")
        let snapshot = playlists
        let target = playlistsURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    private func saveHistory() {
        let snapshot = recentTracks
        let target = historyURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    func selectPlaylist(_ id: String) {
        guard playlists.contains(where: { $0.id == id }) else { return }
        activePlaylistId = id
        savePlaylists()
    }

    func createPlaylist(name: String, tracks: [VideoTrack] = []) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pl = UserPlaylist(name: trimmed, tracks: tracks)
        playlists.append(pl)
        activePlaylistId = pl.id
        savePlaylists()
    }

    func renameActivePlaylist(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let idx = activeIndex
        guard !trimmed.isEmpty, playlists.indices.contains(idx) else { return }
        playlists[idx].name = trimmed
        savePlaylists()
    }

    @discardableResult
    func deleteActivePlaylist() -> Bool {
        let idx = activeIndex
        guard playlists.count > 1, playlists.indices.contains(idx) else { return false }
        playlists.remove(at: idx)
        activePlaylistId = playlists[0].id
        savePlaylists()
        return true
    }

    @discardableResult
    func toggleSaveTrack(_ track: VideoTrack) -> Bool {
        let idx = activeIndex
        guard !track.isPlaylist, playlists.indices.contains(idx) else { return false }
        if let existingIdx = playlists[idx].tracks.firstIndex(where: { $0.id == track.id }) {
            playlists[idx].tracks.remove(at: existingIdx)
            savePlaylists()
            return false
        } else {
            playlists[idx].tracks.append(track)
            savePlaylists()
            return true
        }
    }

    func isSaved(_ trackId: String) -> Bool {
        activePlaylist.tracks.contains(where: { $0.id == trackId })
    }

    func removeTracks(at offsets: IndexSet) {
        let idx = activeIndex
        guard playlists.indices.contains(idx) else { return }
        playlists[idx].tracks.remove(atOffsets: offsets)
        savePlaylists()
    }

    func moveTracks(from source: IndexSet, to destination: Int) {
        let idx = activeIndex
        guard playlists.indices.contains(idx) else { return }
        playlists[idx].tracks.move(fromOffsets: source, toOffset: destination)
        savePlaylists()
    }

    func recordHistory(_ track: VideoTrack) {
        guard !track.isPlaylist, track.id.count == 11 else { return }
        recentTracks.removeAll { $0.id == track.id }
        recentTracks.insert(track, at: 0)
        if recentTracks.count > 30 {
            recentTracks.removeLast(recentTracks.count - 30)
        }
        saveHistory()
    }

    func clearHistory() {
        recentTracks.removeAll()
        saveHistory()
    }
}
