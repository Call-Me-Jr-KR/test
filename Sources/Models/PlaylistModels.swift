import Foundation
import SwiftUI

struct PlaylistTrack: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var url: String
    var addedAt: Date = Date()
}

struct MusicPlaylist: Identifiable, Codable, Equatable {
    var id: String = String(UUID().uuidString.prefix(8))
    var name: String
    var tracks: [PlaylistTrack] = []
}

// Cross-platform compatibility DTO for Windows LiteTuneBrowser playlists.json (PascalCase)
private struct WindowsPlaylistStoreDTO: Codable {
    var Playlists: [WindowsPlaylistDTO]
}

private struct WindowsPlaylistDTO: Codable {
    var Id: String?
    var Name: String
    var Tracks: [WindowsTrackDTO]
}

private struct WindowsTrackDTO: Codable {
    var Title: String
    var Url: String
}

@MainActor
final class PlaylistStore: ObservableObject {
    @Published var playlists: [MusicPlaylist] = []
    @Published var activePlaylistId: String = ""

    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.fileURL = docs.appendingPathComponent("playlists.json")
        load()
    }

    var activePlaylist: MusicPlaylist {
        playlists.first(where: { $0.id == activePlaylistId })
            ?? playlists.first
            ?? MusicPlaylist(name: "Favorites")
    }

    var activePlaylistIndex: Int {
        playlists.firstIndex(where: { $0.id == activePlaylistId }) ?? 0
    }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([MusicPlaylist].self, from: data),
           !decoded.isEmpty {
            playlists = decoded
        } else {
            playlists = [
                MusicPlaylist(name: "Gaming Hype"),
                MusicPlaylist(name: "Chill / Farm"),
                MusicPlaylist(name: "Favorites")
            ]
            save()
        }
        let savedId = UserDefaults.standard.string(forKey: "lt_activePlaylistId") ?? ""
        if playlists.contains(where: { $0.id == savedId }) {
            activePlaylistId = savedId
        } else {
            activePlaylistId = playlists[0].id
        }
    }

    func save() {
        UserDefaults.standard.set(activePlaylistId, forKey: "lt_activePlaylistId")
        if let data = try? JSONEncoder().encode(playlists) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func selectPlaylist(_ id: String) {
        guard playlists.contains(where: { $0.id == id }) else { return }
        activePlaylistId = id
        save()
    }

    @discardableResult
    func createPlaylist(name: String, tracks: [PlaylistTrack] = []) -> MusicPlaylist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pl = MusicPlaylist(name: trimmed, tracks: tracks)
        playlists.append(pl)
        activePlaylistId = pl.id
        save()
        return pl
    }

    func renameActivePlaylist(to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let idx = activePlaylistIndex
        playlists[idx].name = trimmed
        save()
    }

    func deleteActivePlaylist() -> Bool {
        guard playlists.count > 1 else { return false }
        let idx = activePlaylistIndex
        playlists.remove(at: idx)
        activePlaylistId = playlists[0].id
        save()
        return true
    }

    @discardableResult
    func addTrack(title: String, url: String) -> Bool {
        let trimmedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUrl.isEmpty else { return false }
        let idx = activePlaylistIndex
        if playlists[idx].tracks.contains(where: { $0.url.caseInsensitiveCompare(trimmedUrl) == .orderedSame }) {
            return false
        }
        let clean = Self.cleanTitle(title, fallbackUrl: trimmedUrl)
        playlists[idx].tracks.append(PlaylistTrack(title: clean, url: trimmedUrl))
        save()
        return true
    }

    func removeTracks(at offsets: IndexSet) {
        let idx = activePlaylistIndex
        playlists[idx].tracks.remove(atOffsets: offsets)
        save()
    }

    func moveTracks(from source: IndexSet, to destination: Int) {
        let idx = activePlaylistIndex
        playlists[idx].tracks.move(fromOffsets: source, toOffset: destination)
        save()
    }

    // MARK: - Cross-Platform Export / Import (Windows <-> iOS)

    /// Exports playlists in Windows-compatible JSON format (also readable by iOS LiteTune).
    func exportCompatibleJSONURL() -> URL? {
        let dto = WindowsPlaylistStoreDTO(
            Playlists: playlists.map { pl in
                WindowsPlaylistDTO(
                    Id: pl.id,
                    Name: pl.name,
                    Tracks: pl.tracks.map { WindowsTrackDTO(Title: $0.title, Url: $0.url) }
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(dto) else { return nil }
        let outUrl = FileManager.default.temporaryDirectory.appendingPathComponent("playlists.json")
        do {
            try data.write(to: outUrl, options: .atomic)
            return outUrl
        } catch {
            return nil
        }
    }

    /// Imports playlists from either Windows LiteTuneBrowser (`{ "Playlists": [...] }`) or iOS LiteTune (`[...]`).
    func importJSON(from url: URL) -> (importedPlaylists: Int, importedTracks: Int) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else { return (0, 0) }

        var incoming: [MusicPlaylist] = []

        if let winStore = try? JSONDecoder().decode(WindowsPlaylistStoreDTO.self, from: data) {
            incoming = winStore.Playlists.map { dto in
                let tracks = dto.Tracks.map { PlaylistTrack(title: $0.Title, url: $0.Url) }
                return MusicPlaylist(
                    id: (dto.Id?.isEmpty == false) ? dto.Id! : String(UUID().uuidString.prefix(8)),
                    name: dto.Name,
                    tracks: tracks
                )
            }
        } else if let iosList = try? JSONDecoder().decode([MusicPlaylist].self, from: data) {
            incoming = iosList
        } else {
            return (0, 0)
        }

        var addedPlaylists = 0
        var addedTracks = 0

        for pl in incoming {
            if let existingIdx = playlists.firstIndex(where: { $0.name.caseInsensitiveCompare(pl.name) == .orderedSame }) {
                for t in pl.tracks {
                    if !playlists[existingIdx].tracks.contains(where: { $0.url.caseInsensitiveCompare(t.url) == .orderedSame }) {
                        playlists[existingIdx].tracks.append(t)
                        addedTracks += 1
                    }
                }
            } else {
                playlists.append(pl)
                addedPlaylists += 1
                addedTracks += pl.tracks.count
            }
        }

        if addedPlaylists > 0 || addedTracks > 0 {
            save()
        }
        return (addedPlaylists, addedTracks)
    }

    static func cleanTitle(_ raw: String, fallbackUrl: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [
            " - YouTube Music",
            " - YouTube",
            " — KONG_TUBE Radio",
            " — KONG_TUBE",
            " — LiteTune Radio",
            " — LiteTune"
        ] {
            if t.lowercased().hasSuffix(suffix.lowercased()) {
                t = String(t.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if t.isEmpty || t.caseInsensitiveCompare("YouTube") == .orderedSame {
            return fallbackUrl
        }
        return t
    }
}

@MainActor
final class AppSettings: ObservableObject {
    @Published var audioOnlyEco: Bool {
        didSet { UserDefaults.standard.set(audioOnlyEco, forKey: "lt_audioOnly") }
    }
    @Published var adBlockEnabled: Bool {
        didSet { UserDefaults.standard.set(adBlockEnabled, forKey: "lt_adBlock") }
    }
    @Published var blockImages: Bool {
        didSet { UserDefaults.standard.set(blockImages, forKey: "lt_blockImages") }
    }
    @Published var mixWithGames: Bool {
        didSet { UserDefaults.standard.set(mixWithGames, forKey: "lt_mixWithGames") }
    }
    @Published var musicVolume: Int {
        didSet { UserDefaults.standard.set(musicVolume, forKey: "lt_musicVolume") }
    }
    @Published var isMuted: Bool = false
    @Published var shuffleEnabled: Bool {
        didSet { UserDefaults.standard.set(shuffleEnabled, forKey: "lt_shuffle") }
    }
    @Published var repeatPlaylist: Bool {
        didSet { UserDefaults.standard.set(repeatPlaylist, forKey: "lt_repeat") }
    }
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "lt_playbackSpeed") }
    }
    /// "auto" (Desktop for YT Music, Mobile for others), "desktop", or "mobile"
    @Published var userAgentMode: String {
        didSet { UserDefaults.standard.set(userAgentMode, forKey: "lt_uaMode") }
    }
    @Published var lastUrl: String {
        didSet { UserDefaults.standard.set(lastUrl, forKey: "lt_lastUrl") }
    }

    // KONG SHIELD — Next-Gen 5-Layer AdBlock Settings
    /// "standard", "aggressive", "nuclear"
    @Published var shieldLevel: String {
        didSet { UserDefaults.standard.set(shieldLevel, forKey: "lt_shieldLevel") }
    }
    @Published var ytDeepPruner: Bool {
        didSet { UserDefaults.standard.set(ytDeepPruner, forKey: "lt_ytDeepPruner") }
    }
    @Published var antiAdBlockKiller: Bool {
        didSet { UserDefaults.standard.set(antiAdBlockKiller, forKey: "lt_antiAdBlock") }
    }
    @Published var trackerShield: Bool {
        didSet { UserDefaults.standard.set(trackerShield, forKey: "lt_trackerShield") }
    }
    @Published var annoyanceBlocker: Bool {
        didSet { UserDefaults.standard.set(annoyanceBlocker, forKey: "lt_annoyanceBlocker") }
    }
    @Published var hideYouTubeShorts: Bool {
        didSet { UserDefaults.standard.set(hideYouTubeShorts, forKey: "lt_hideShorts") }
    }
    @Published var customBlockedDomains: [String] {
        didSet { UserDefaults.standard.set(customBlockedDomains, forKey: "lt_customDomains") }
    }
    @Published var customHiddenSelectors: [String] {
        didSet { UserDefaults.standard.set(customHiddenSelectors, forKey: "lt_customSelectors") }
    }
    @Published var leakDetectorEnabled: Bool {
        didSet { UserDefaults.standard.set(leakDetectorEnabled, forKey: "lt_leakDetector") }
    }
    @Published var lifetimeBlockedCount: Int {
        didSet { UserDefaults.standard.set(lifetimeBlockedCount, forKey: "lt_lifetimeBlocked") }
    }

    init() {
        let d = UserDefaults.standard
        self.audioOnlyEco = d.object(forKey: "lt_audioOnly") as? Bool ?? true
        self.adBlockEnabled = d.object(forKey: "lt_adBlock") as? Bool ?? true
        self.blockImages = d.object(forKey: "lt_blockImages") as? Bool ?? false
        self.mixWithGames = d.object(forKey: "lt_mixWithGames") as? Bool ?? true
        self.musicVolume = d.object(forKey: "lt_musicVolume") as? Int ?? 80
        self.shuffleEnabled = d.object(forKey: "lt_shuffle") as? Bool ?? false
        self.repeatPlaylist = d.object(forKey: "lt_repeat") as? Bool ?? true
        let savedSpeed = d.double(forKey: "lt_playbackSpeed")
        self.playbackSpeed = (savedSpeed >= 0.5 && savedSpeed <= 2.0) ? savedSpeed : 1.0
        self.userAgentMode = d.string(forKey: "lt_uaMode") ?? "auto"
        self.lastUrl = d.string(forKey: "lt_lastUrl") ?? "https://music.youtube.com"

        self.shieldLevel = d.string(forKey: "lt_shieldLevel") ?? "aggressive"
        self.ytDeepPruner = d.object(forKey: "lt_ytDeepPruner") as? Bool ?? true
        self.antiAdBlockKiller = d.object(forKey: "lt_antiAdBlock") as? Bool ?? true
        self.trackerShield = d.object(forKey: "lt_trackerShield") as? Bool ?? true
        self.annoyanceBlocker = d.object(forKey: "lt_annoyanceBlocker") as? Bool ?? true
        self.hideYouTubeShorts = d.object(forKey: "lt_hideShorts") as? Bool ?? false
        self.customBlockedDomains = d.stringArray(forKey: "lt_customDomains") ?? []
        self.customHiddenSelectors = d.stringArray(forKey: "lt_customSelectors") ?? []
        self.leakDetectorEnabled = d.object(forKey: "lt_leakDetector") as? Bool ?? true
        self.lifetimeBlockedCount = d.integer(forKey: "lt_lifetimeBlocked")
    }

    func applyShieldPreset(_ level: String) {
        shieldLevel = level
        adBlockEnabled = true
        switch level {
        case "standard":
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = false
            annoyanceBlocker = false
            hideYouTubeShorts = false
        case "nuclear":
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = true
            annoyanceBlocker = true
            hideYouTubeShorts = true
        default: // "aggressive"
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = true
            annoyanceBlocker = true
            hideYouTubeShorts = false
        }
    }
}
