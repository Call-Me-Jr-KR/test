import Foundation
import SwiftUI

enum AppStoragePaths {
    static var appSupportDir: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("KONG_TUBE", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func migratedFileURL(fileName: String) -> URL {
        let fm = FileManager.default
        let dest = appSupportDir.appendingPathComponent(fileName)
        if !fm.fileExists(atPath: dest.path) {
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let legacy = docs.appendingPathComponent(fileName)
            if fm.fileExists(atPath: legacy.path) {
                try? fm.moveItem(at: legacy, to: dest)
            }
        }
        return dest
    }

    static func migratedDirectoryURL(dirName: String) -> URL {
        let fm = FileManager.default
        let dest = appSupportDir.appendingPathComponent(dirName, isDirectory: true)
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let legacy = docs.appendingPathComponent(dirName, isDirectory: true)
        if !fm.fileExists(atPath: dest.path), fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dest)
        }
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        return dest
    }
}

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
    @Published private(set) var playlists: [MusicPlaylist] = []
    @Published var activePlaylistId: String = ""

    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "com.litetune.playlist.io", qos: .utility)

    init() {
        self.fileURL = AppStoragePaths.migratedFileURL(fileName: "playlists.json")
        load()
    }

    var activePlaylist: MusicPlaylist {
        playlists.first(where: { $0.id == activePlaylistId })
            ?? playlists.first
            ?? MusicPlaylist(name: "Favorites")
    }

    var activePlaylistIndex: Int {
        if let idx = playlists.firstIndex(where: { $0.id == activePlaylistId }) {
            return idx
        }
        return 0
    }

    func load() {
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: fileURL.path)
        if exists {
            do {
                let data = try Data(contentsOf: fileURL)
                let decoded = try JSONDecoder().decode([MusicPlaylist].self, from: data)
                if !decoded.isEmpty {
                    playlists = decoded
                } else {
                    seedDefaults(shouldSave: false)
                }
            } catch {
                // Preserve corrupt/unreadable file as backup instead of silently wiping user playlists
                let backupName = "playlists.backup.\(Int(Date().timeIntervalSince1970)).json"
                let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent(backupName)
                try? fm.copyItem(at: fileURL, to: backupURL)
                seedDefaults(shouldSave: false)
            }
        } else {
            seedDefaults(shouldSave: true)
        }

        let savedId = UserDefaults.standard.string(forKey: "lt_activePlaylistId") ?? ""
        if playlists.contains(where: { $0.id == savedId }) {
            activePlaylistId = savedId
        } else if let first = playlists.first {
            activePlaylistId = first.id
        }
    }

    private func seedDefaults(shouldSave: Bool) {
        playlists = [
            MusicPlaylist(name: "เพลงโปรด")
        ]
        if shouldSave {
            save()
        }
    }

    func save() {
        UserDefaults.standard.set(activePlaylistId, forKey: "lt_activePlaylistId")
        let snapshot = playlists
        let targetURL = fileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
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
        var uniqueId = String(UUID().uuidString.prefix(8))
        while playlists.contains(where: { $0.id == uniqueId }) {
            uniqueId = String(UUID().uuidString.prefix(8))
        }
        let pl = MusicPlaylist(id: uniqueId, name: trimmed, tracks: tracks)
        playlists.append(pl)
        activePlaylistId = pl.id
        save()
        return pl
    }

    func renameActivePlaylist(to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let idx = activePlaylistIndex
        guard !trimmed.isEmpty, playlists.indices.contains(idx) else { return }
        playlists[idx].name = trimmed
        save()
    }

    func deleteActivePlaylist() -> Bool {
        let idx = activePlaylistIndex
        guard playlists.count > 1, playlists.indices.contains(idx) else { return false }
        playlists.remove(at: idx)
        activePlaylistId = playlists[0].id
        save()
        return true
    }

    @discardableResult
    func addTrack(title: String, url: String) -> Bool {
        let trimmedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let idx = activePlaylistIndex
        guard !trimmedUrl.isEmpty, playlists.indices.contains(idx) else { return false }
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
        guard playlists.indices.contains(idx) else { return }
        let valid = IndexSet(offsets.filter { playlists[idx].tracks.indices.contains($0) })
        guard !valid.isEmpty else { return }
        playlists[idx].tracks.remove(atOffsets: valid)
        save()
    }

    func moveTracks(from source: IndexSet, to destination: Int) {
        let idx = activePlaylistIndex
        guard playlists.indices.contains(idx) else { return }
        let count = playlists[idx].tracks.count
        let clampedDest = max(0, min(count, destination))
        let valid = IndexSet(source.filter { playlists[idx].tracks.indices.contains($0) })
        guard !valid.isEmpty else { return }
        playlists[idx].tracks.move(fromOffsets: valid, toOffset: clampedDest)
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
        return importJSONData(data)
    }

    func importJSONAsync(from url: URL) async -> (importedPlaylists: Int, importedTracks: Int) {
        let data: Data? = await Task.detached(priority: .utility) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }.value
        guard let data else { return (0, 0) }
        return importJSONData(data)
    }

    private func importJSONData(_ data: Data) -> (importedPlaylists: Int, importedTracks: Int) {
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

        for rawPl in incoming {
            let cleanName = rawPl.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }

            // Deduplicate & validate incoming tracks
            var sanitizedTracks: [PlaylistTrack] = []
            var seenUrls = Set<String>()
            for t in rawPl.tracks {
                let u = t.url.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !u.isEmpty else { continue }
                let key = u.lowercased()
                guard !seenUrls.contains(key) else { continue }
                seenUrls.insert(key)
                sanitizedTracks.append(PlaylistTrack(
                    title: Self.cleanTitle(t.title, fallbackUrl: u),
                    url: u
                ))
            }

            if let existingIdx = playlists.firstIndex(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
                for t in sanitizedTracks {
                    if !playlists[existingIdx].tracks.contains(where: { $0.url.caseInsensitiveCompare(t.url) == .orderedSame }) {
                        playlists[existingIdx].tracks.append(t)
                        addedTracks += 1
                    }
                }
            } else {
                var newId = rawPl.id.trimmingCharacters(in: .whitespacesAndNewlines)
                if newId.isEmpty || playlists.contains(where: { $0.id == newId }) {
                    newId = String(UUID().uuidString.prefix(8))
                    while playlists.contains(where: { $0.id == newId }) {
                        newId = String(UUID().uuidString.prefix(8))
                    }
                }
                let cleanPl = MusicPlaylist(id: newId, name: cleanName, tracks: sanitizedTracks)
                playlists.append(cleanPl)
                addedPlaylists += 1
                addedTracks += sanitizedTracks.count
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
    @Published var repeatOneEnabled: Bool {
        didSet { UserDefaults.standard.set(repeatOneEnabled, forKey: "lt_repeatOne") }
    }
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "lt_playbackSpeed") }
    }
    @Published var varispeedPitchEnabled: Bool {
        didSet { UserDefaults.standard.set(varispeedPitchEnabled, forKey: "lt_varispeedPitch") }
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
    @Published var sponsorBlockEnabled: Bool {
        didSet { UserDefaults.standard.set(sponsorBlockEnabled, forKey: "lt_sponsorBlock") }
    }
    @Published var sponsorSkipNonMusic: Bool {
        didSet { UserDefaults.standard.set(sponsorSkipNonMusic, forKey: "lt_sbNonMusic") }
    }
    @Published var useWebSessionForYouTube: Bool {
        didSet { UserDefaults.standard.set(useWebSessionForYouTube, forKey: "lt_useWebSessionYT") }
    }
    @Published var returnDislikeEnabled: Bool {
        didSet { UserDefaults.standard.set(returnDislikeEnabled, forKey: "lt_returnDislike") }
    }
    @Published var oledPureBlackEnabled: Bool {
        didSet { UserDefaults.standard.set(oledPureBlackEnabled, forKey: "lt_oledBlack") }
    }
    @Published var preventScreenSleep: Bool {
        didSet { UserDefaults.standard.set(preventScreenSleep, forKey: "lt_preventSleep") }
    }
    @Published var rememberPlaybackPosition: Bool {
        didSet { UserDefaults.standard.set(rememberPlaybackPosition, forKey: "lt_rememberPos") }
    }
    @Published var lifetimeBlockedCount: Int {
        didSet { scheduleFlushLifetimeBlocked() }
    }
    private var flushBlockedTask: Task<Void, Never>? = nil

    private func scheduleFlushLifetimeBlocked() {
        let value = lifetimeBlockedCount
        flushBlockedTask?.cancel()
        flushBlockedTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(value, forKey: "lt_lifetimeBlocked")
        }
    }

    init() {
        let d = UserDefaults.standard
        self.audioOnlyEco = d.object(forKey: "lt_audioOnly") as? Bool ?? true
        self.adBlockEnabled = d.object(forKey: "lt_adBlock") as? Bool ?? true
        self.blockImages = d.object(forKey: "lt_blockImages") as? Bool ?? false
        // Default false so Lock Screen / Control Center Now Playing & Prev/Next controls work out of the box on iOS.
        self.mixWithGames = d.object(forKey: "lt_mixWithGames") as? Bool ?? false
        let rawVol = d.object(forKey: "lt_musicVolume") as? Int ?? 80
        self.musicVolume = max(0, min(100, rawVol))
        self.shuffleEnabled = d.object(forKey: "lt_shuffle") as? Bool ?? false
        self.repeatPlaylist = d.object(forKey: "lt_repeat") as? Bool ?? true
        self.repeatOneEnabled = d.object(forKey: "lt_repeatOne") as? Bool ?? false
        let savedSpeed = d.double(forKey: "lt_playbackSpeed")
        self.playbackSpeed = (savedSpeed >= 0.5 && savedSpeed <= 2.0) ? savedSpeed : 1.0
        self.varispeedPitchEnabled = d.object(forKey: "lt_varispeedPitch") as? Bool ?? false
        self.userAgentMode = d.string(forKey: "lt_uaMode") ?? "auto"
        let savedUrl = d.string(forKey: "lt_lastUrl") ?? "https://music.youtube.com"
        self.lastUrl = (savedUrl == "about:blank" || savedUrl.isEmpty) ? "https://music.youtube.com" : savedUrl

        self.shieldLevel = d.string(forKey: "lt_shieldLevel") ?? "aggressive"
        self.ytDeepPruner = d.object(forKey: "lt_ytDeepPruner") as? Bool ?? true
        self.antiAdBlockKiller = d.object(forKey: "lt_antiAdBlock") as? Bool ?? true
        self.trackerShield = d.object(forKey: "lt_trackerShield") as? Bool ?? true
        self.annoyanceBlocker = d.object(forKey: "lt_annoyanceBlocker") as? Bool ?? true
        self.hideYouTubeShorts = d.object(forKey: "lt_hideShorts") as? Bool ?? false
        let rawDomains = d.stringArray(forKey: "lt_customDomains") ?? []
        let safeDomains = rawDomains.filter { !ContentBlockerRules.isProtectedDomain($0) }
        self.customBlockedDomains = safeDomains
        if safeDomains.count != rawDomains.count {
            d.set(safeDomains, forKey: "lt_customDomains")
        }

        let rawSelectors = d.stringArray(forKey: "lt_customSelectors") ?? []
        let safeSelectors = rawSelectors.filter { !ContentBlockerRules.isUnsafeHiddenSelector($0) }
        self.customHiddenSelectors = safeSelectors
        if safeSelectors.count != rawSelectors.count {
            d.set(safeSelectors, forKey: "lt_customSelectors")
        }
        self.leakDetectorEnabled = d.object(forKey: "lt_leakDetector") as? Bool ?? true
        self.sponsorBlockEnabled = d.object(forKey: "lt_sponsorBlock") as? Bool ?? true
        self.sponsorSkipNonMusic = d.object(forKey: "lt_sbNonMusic") as? Bool ?? true
        self.useWebSessionForYouTube = d.object(forKey: "lt_useWebSessionYT") as? Bool ?? true
        self.returnDislikeEnabled = d.object(forKey: "lt_returnDislike") as? Bool ?? true
        self.oledPureBlackEnabled = d.object(forKey: "lt_oledBlack") as? Bool ?? false
        self.preventScreenSleep = d.object(forKey: "lt_preventSleep") as? Bool ?? false
        self.rememberPlaybackPosition = d.object(forKey: "lt_rememberPos") as? Bool ?? true
        self.lifetimeBlockedCount = d.integer(forKey: "lt_lifetimeBlocked")
    }

    func applyShieldPreset(_ level: String) {
        adBlockEnabled = true
        switch level {
        case "standard":
            shieldLevel = "standard"
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = false
            annoyanceBlocker = false
            hideYouTubeShorts = false
        case "nuclear":
            shieldLevel = "nuclear"
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = true
            annoyanceBlocker = true
            hideYouTubeShorts = true
        default: // "aggressive"
            shieldLevel = "aggressive"
            ytDeepPruner = true
            antiAdBlockKiller = true
            trackerShield = true
            annoyanceBlocker = true
            hideYouTubeShorts = false
        }
    }

    func markCustomShieldLevelIfNeeded() {
        if ytDeepPruner && antiAdBlockKiller && !trackerShield && !annoyanceBlocker && !hideYouTubeShorts {
            shieldLevel = "standard"
        } else if ytDeepPruner && antiAdBlockKiller && trackerShield && annoyanceBlocker && !hideYouTubeShorts {
            shieldLevel = "aggressive"
        } else if ytDeepPruner && antiAdBlockKiller && trackerShield && annoyanceBlocker && hideYouTubeShorts {
            shieldLevel = "nuclear"
        } else {
            shieldLevel = "custom"
        }
    }
}
