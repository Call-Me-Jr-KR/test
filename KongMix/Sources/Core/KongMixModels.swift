import Foundation
import SwiftUI

struct MixTrack: Identifiable, Codable, Equatable {
    let id: String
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

@MainActor
final class MixLibraryStore: ObservableObject {
    @Published var recentTracks: [MixTrack] = []
    @Published var favoriteTracks: [MixTrack] = []

    private let recentKey = "kongmix_recent_v1"
    private let favKey = "kongmix_fav_v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: recentKey),
           let decoded = try? JSONDecoder().decode([MixTrack].self, from: d) {
            recentTracks = decoded
        }
        if let d = UserDefaults.standard.data(forKey: favKey),
           let decoded = try? JSONDecoder().decode([MixTrack].self, from: d) {
            favoriteTracks = decoded
        }
    }

    func record(_ track: MixTrack) {
        guard !track.isPlaylist else { return }
        recentTracks.removeAll { $0.id == track.id }
        recentTracks.insert(track, at: 0)
        if recentTracks.count > 40 { recentTracks = Array(recentTracks.prefix(40)) }
        if let d = try? JSONEncoder().encode(recentTracks) {
            UserDefaults.standard.set(d, forKey: recentKey)
        }
    }

    func toggleFavorite(_ track: MixTrack) -> Bool {
        if let idx = favoriteTracks.firstIndex(where: { $0.id == track.id }) {
            favoriteTracks.remove(at: idx)
            saveFavs()
            return false
        } else {
            favoriteTracks.insert(track, at: 0)
            saveFavs()
            return true
        }
    }

    func isFavorite(_ id: String) -> Bool {
        favoriteTracks.contains { $0.id == id }
    }

    private func saveFavs() {
        if let d = try? JSONEncoder().encode(favoriteTracks) {
            UserDefaults.standard.set(d, forKey: favKey)
        }
    }
}
