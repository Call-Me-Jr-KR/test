import Foundation

struct YouTubeVideoItem: Identifiable, Codable, Equatable {
    let id: String // 11-character YouTube videoId, or "pl_<playlistId>" for playlist cards
    let title: String
    let channel: String
    let durationText: String
    let viewCountText: String
    let isLive: Bool
    var thumbnailUrl: String
    var playlistId: String? = nil

    var isPlaylist: Bool {
        if let pid = playlistId, !pid.isEmpty { return true }
        return false
    }

    var watchUrl: String {
        if let pid = playlistId, !pid.isEmpty {
            return "https://www.youtube.com/playlist?list=\(pid)"
        }
        return "https://www.youtube.com/watch?v=\(id)"
    }

    init(
        id: String,
        title: String,
        channel: String = "",
        durationText: String = "",
        viewCountText: String = "",
        isLive: Bool = false,
        thumbnailUrl: String? = nil,
        playlistId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.channel = channel
        self.durationText = durationText
        self.viewCountText = viewCountText
        self.isLive = isLive
        let defaultThumb = (playlistId != nil || id.hasPrefix("pl_")) ? "" : "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
        self.thumbnailUrl = thumbnailUrl ?? defaultThumb
        self.playlistId = playlistId
    }
}

struct ExtractedStream: Equatable {
    let videoId: String
    let title: String
    let channel: String
    let durationSeconds: Double
    let isLive: Bool
    let hlsUrl: URL?
    let audioUrl: URL?
    let muxedVideoUrl: URL?
    let adaptiveVideoUrl: URL?
    let userAgent: String
    let sourceClient: String
    var extractedAt: Date = Date()

    var isExpired: Bool {
        Date().timeIntervalSince(extractedAt) > 3600 // Refresh YouTube signed URLs after 1 hour
    }

    func preferredUrl(audioOnly: Bool) -> URL? {
        if isLive {
            return hlsUrl ?? muxedVideoUrl ?? audioUrl
        }
        if audioOnly {
            return audioUrl ?? hlsUrl ?? muxedVideoUrl
        }
        // In Video HD mode, only return actual video streams (HLS or muxed MP4).
        // If YouTube only provides audio-only adaptive streams, return nil so clean Video Player handles HD video.
        return hlsUrl ?? muxedVideoUrl
    }
}

struct MusicCategory: Identifiable, Equatable {
    let id: String
    let title: String
    let icon: String
    let query: String

    private static var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }

    static var presets: [MusicCategory] {
        let y = currentYear
        return [
            MusicCategory(id: "thai", title: "เพลงไทยฮิต", icon: "flame.fill", query: "เพลงไทย ฮิต ใหม่ล่าสุด \(y)"),
            MusicCategory(id: "pop", title: "สากลฮิต", icon: "globe", query: "top pop hits music \(y)"),
            MusicCategory(id: "lofi", title: "Lo-Fi / ชิล", icon: "headphones", query: "lofi hip hop chill beats"),
            MusicCategory(id: "gaming", title: "Gaming / EDM", icon: "gamecontroller.fill", query: "gaming edm hype mix bass"),
            MusicCategory(id: "kpop", title: "K-Pop", icon: "sparkles", query: "kpop hits playlist \(y)"),
            MusicCategory(id: "hiphop", title: "Hip-Hop", icon: "music.mic", query: "thai hip hop rap music"),
            MusicCategory(id: "live", title: "Live 24 ชม.", icon: "dot.radiowaves.left.and.right", query: "lofi live music 24/7 radio")
        ]
    }
}

struct RadioStation: Identifiable, Equatable {
    let id: String
    let name: String
    let desc: String
    let streamUrl: String

    static let presets: [RadioStation] = [
        RadioStation(id: "groovesalad", name: "SomaFM Groove Salad", desc: "Chillout / Ambient", streamUrl: "https://ice1.somafm.com/groovesalad-128-mp3"),
        RadioStation(id: "lush", name: "SomaFM Lush", desc: "Mellow Electronic", streamUrl: "https://ice1.somafm.com/lush-128-mp3"),
        RadioStation(id: "vaporwaves", name: "SomaFM Vaporwaves", desc: "Vaporwave / Lo-Fi", streamUrl: "https://ice1.somafm.com/vaporwaves-128-mp3"),
        RadioStation(id: "dronezone", name: "SomaFM Drone Zone", desc: "Deep Focus Ambient", streamUrl: "https://ice1.somafm.com/dronezone-128-mp3"),
        RadioStation(id: "defcon", name: "SomaFM DEF CON", desc: "Gaming / Electronic", streamUrl: "https://ice1.somafm.com/defcon-128-mp3"),
        RadioStation(id: "indiepop", name: "SomaFM Indie Pop", desc: "Indie Rock", streamUrl: "https://ice1.somafm.com/indiepop-128-mp3"),
        RadioStation(id: "nightride", name: "Nightride FM", desc: "Synthwave 24/7", streamUrl: "https://stream.nightride.fm/nightride.mp3"),
        RadioStation(id: "chillsynth", name: "Chillsynth FM", desc: "Chill Synthwave", streamUrl: "https://stream.nightride.fm/chillsynth.mp3"),
        RadioStation(id: "radioparadise", name: "Radio Paradise", desc: "Mellow Mix", streamUrl: "https://stream.radioparadise.com/mellow-128")
    ]
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published var recentVideos: [YouTubeVideoItem] = []

    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "com.litetune.history.io", qos: .utility)

    init() {
        self.fileURL = AppStoragePaths.migratedFileURL(fileName: "recent_history.json")
        load()
    }

    func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            recentVideos = try JSONDecoder().decode([YouTubeVideoItem].self, from: data)
        } catch {
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("recent_history.backup.\(Int(Date().timeIntervalSince1970)).json")
            try? fm.copyItem(at: fileURL, to: backup)
        }
    }

    func save() {
        let snapshot = recentVideos
        let targetURL = fileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    func record(_ video: YouTubeVideoItem) {
        guard !video.isPlaylist, !video.id.isEmpty else { return }
        recentVideos.removeAll { $0.id == video.id }
        recentVideos.insert(video, at: 0)
        if recentVideos.count > 40 {
            recentVideos.removeLast(recentVideos.count - 40)
        }
        save()
    }

    func updateMetadata(videoId: String, title: String, channel: String) {
        guard let idx = recentVideos.firstIndex(where: { $0.id == videoId }) else { return }
        let old = recentVideos[idx]
        let newTitle = title.isEmpty ? old.title : title
        let newChannel = channel.isEmpty ? old.channel : channel
        guard newTitle != old.title || newChannel != old.channel else { return }
        recentVideos[idx] = YouTubeVideoItem(
            id: old.id,
            title: newTitle,
            channel: newChannel,
            durationText: old.durationText,
            viewCountText: old.viewCountText,
            isLive: old.isLive,
            thumbnailUrl: old.thumbnailUrl,
            playlistId: old.playlistId
        )
        save()
    }

    func clear() {
        recentVideos.removeAll()
        save()
    }
}
