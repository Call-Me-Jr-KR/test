import Foundation
import SwiftUI

struct MixWaveformSlice: Equatable {
    let low: Double   // Sub & Bass (<250Hz) -> Deep Blue (rekordbox)
    let mid: Double   // Vocals & Synths -> Amber / Orange
    let high: Double  // Hi-hats & Air (>2.5kHz) -> Crisp White / Cyan
    var peak: Double { max(low, max(mid, high)) }
}

struct MixRecordingItem: Identifiable, Equatable {
    let id: String
    let url: URL
    let name: String
    let createdAt: Date
    let fileSizeBytes: Int64

    var formattedSize: String {
        let mb = Double(fileSizeBytes) / (1024.0 * 1024.0)
        return mb >= 1.0 ? String(format: "%.1f MB", mb) : String(format: "%.0f KB", Double(fileSizeBytes) / 1024.0)
    }
}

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
    /// DJ Setlist / Crate: queued tracks prepared for mixing; auto-removed when finished!
    @Published var crateTracks: [MixTrack] = []
    /// Remembered base BPM per YouTube videoId (persisted across app launches)
    @Published var savedBPMs: [String: Double] = [:]
    /// Automatically remove a track from Crate (and free finished slot) when playback ends
    @Published var autoRemoveFinishedFromCrate: Bool = true {
        didSet { UserDefaults.standard.set(autoRemoveFinishedFromCrate, forKey: autoRemoveKey) }
    }
    /// Automatically sync tempo of newly loaded track to the active deck's BPM
    @Published var autoMatchBPM: Bool = true {
        didSet { UserDefaults.standard.set(autoMatchBPM, forKey: autoBPMKey) }
    }
    /// Pioneer rekordbox 3-Band RGB Colored Waveform (true) vs Classic Deck Color (false)
    @Published var rgbWaveformMode: Bool = true {
        didSet { UserDefaults.standard.set(rgbWaveformMode, forKey: rgbWaveKey) }
    }

    private let recentKey = "kongmix_recent_v1"
    private let crateKey = "kongmix_crate_v1"
    private let bpmKey = "kongmix_bpm_map_v1"
    private let autoRemoveKey = "kongmix_autoremove_v1"
    private let autoBPMKey = "kongmix_autobpm_v1"
    private let rgbWaveKey = "kongmix_rgbwave_v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: recentKey),
           let decoded = try? JSONDecoder().decode([MixTrack].self, from: d) {
            recentTracks = decoded
        }
        if let d = UserDefaults.standard.data(forKey: crateKey),
           let decoded = try? JSONDecoder().decode([MixTrack].self, from: d) {
            crateTracks = decoded
        }
        if let d = UserDefaults.standard.data(forKey: bpmKey),
           let decoded = try? JSONDecoder().decode([String: Double].self, from: d) {
            savedBPMs = decoded
        }
        if UserDefaults.standard.object(forKey: autoRemoveKey) != nil {
            autoRemoveFinishedFromCrate = UserDefaults.standard.bool(forKey: autoRemoveKey)
        }
        if UserDefaults.standard.object(forKey: autoBPMKey) != nil {
            autoMatchBPM = UserDefaults.standard.bool(forKey: autoBPMKey)
        }
        if UserDefaults.standard.object(forKey: rgbWaveKey) != nil {
            rgbWaveformMode = UserDefaults.standard.bool(forKey: rgbWaveKey)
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

    // MARK: - DJ Crate / Setlist

    func addToCrate(_ track: MixTrack) -> Bool {
        guard !track.isPlaylist else { return false }
        if crateTracks.contains(where: { $0.id == track.id }) { return false }
        crateTracks.append(track)
        saveCrate()
        return true
    }

    func removeFromCrate(videoId: String) {
        let before = crateTracks.count
        crateTracks.removeAll { $0.id == videoId }
        if crateTracks.count != before { saveCrate() }
    }

    func clearCrate() {
        crateTracks.removeAll()
        saveCrate()
    }

    func isInCrate(_ videoId: String) -> Bool {
        crateTracks.contains { $0.id == videoId }
    }

    private func saveCrate() {
        if let d = try? JSONEncoder().encode(crateTracks) {
            UserDefaults.standard.set(d, forKey: crateKey)
        }
    }

    // MARK: - Persistent BPM Memory

    func saveBPM(_ bpm: Double, for videoId: String) {
        guard bpm >= 60 && bpm <= 200, !videoId.isEmpty else { return }
        savedBPMs[videoId] = bpm.rounded()
        if let d = try? JSONEncoder().encode(savedBPMs) {
            UserDefaults.standard.set(d, forKey: bpmKey)
        }
    }

    func rememberedBPM(for videoId: String) -> Double? {
        savedBPMs[videoId]
    }
}
