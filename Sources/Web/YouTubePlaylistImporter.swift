import Foundation

struct ImportedYouTubePlaylist {
    let title: String
    let tracks: [PlaylistTrack]
}

enum YouTubeImportError: LocalizedError {
    case invalidPlaylistUrl
    case fetchFailed
    case noTracksFound

    var errorDescription: String? {
        switch self {
        case .invalidPlaylistUrl:
            return "ไม่พบรหัสเพลย์ลิสต์ (list=...) ในลิงก์นี้"
        case .fetchFailed:
            return "ไม่สามารถโหลดข้อมูลเพลย์ลิสต์จาก YouTube ได้ (ตรวจสอบอินเทอร์เน็ตหรือตั้งค่าเพลย์ลิสต์เป็น Public/Unlisted)"
        case .noTracksFound:
            return "ไม่พบรายชื่อเพลงในเพลย์ลิสต์นี้ (เพลย์ลิสต์อาจตั้งเป็น Private)"
        }
    }
}

enum YouTubePlaylistImporter {
    static func importFromUrl(_ rawUrl: String) async throws -> ImportedYouTubePlaylist {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let listId = extractListId(from: trimmed) else {
            throw YouTubeImportError.invalidPlaylistUrl
        }

        let isYTMusic = trimmed.lowercased().contains("music.youtube.com")
        var comps = URLComponents(string: "https://www.youtube.com/playlist")
        comps?.queryItems = [
            URLQueryItem(name: "list", value: listId),
            URLQueryItem(name: "hl", value: "en")
        ]
        guard let fetchUrl = comps?.url else {
            throw YouTubeImportError.invalidPlaylistUrl
        }

        var req = URLRequest(url: fetchUrl)
        req.timeoutInterval = 15
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw YouTubeImportError.fetchFailed
        }

        guard let jsonData = extractInitialDataJSONBytes(from: data),
              let root = try? JSONSerialization.jsonObject(with: jsonData, options: []) else {
            throw YouTubeImportError.noTracksFound
        }

        var playlistTitle = "YouTube Playlist"
        var tracks: [PlaylistTrack] = []
        var seenIds = Set<String>()
        let baseWatch = isYTMusic ? "https://music.youtube.com/watch?v=" : "https://www.youtube.com/watch?v="

        extractFromNode(
            root,
            baseWatch: baseWatch,
            playlistTitle: &playlistTitle,
            tracks: &tracks,
            seenIds: &seenIds
        )

        guard !tracks.isEmpty else {
            throw YouTubeImportError.noTracksFound
        }

        return ImportedYouTubePlaylist(title: playlistTitle, tracks: tracks)
    }

    private static func isValidPlaylistId(_ id: String) -> Bool {
        guard id.count >= 10 && id.count <= 128 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func extractListId(from input: String) -> String? {
        if let url = URL(string: input),
           let host = url.host?.lowercased(),
           (host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" || host.hasSuffix(".youtu.be")),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let list = comps.queryItems?.first(where: { $0.name == "list" })?.value,
           isValidPlaylistId(list) {
            return list
        }
        // Fallback: user pasted raw playlist ID (e.g. PL..., OLAK5uy_..., RD...)
        if !input.contains(" "), !input.contains("/"), isValidPlaylistId(input) {
            return input
        }
        return nil
    }

    /// Scans raw UTF-8 bytes so Thai combining characters never merge with `"` or `\` into grapheme clusters.
    private static func extractInitialDataJSONBytes(from data: Data) -> Data? {
        let markers = [
            "var ytInitialData = ",
            "window[\"ytInitialData\"] = ",
            "ytInitialData = "
        ]
        var markerEnd: Data.Index? = nil
        for m in markers {
            if let mData = m.data(using: .utf8), let range = data.range(of: mData) {
                markerEnd = range.upperBound
                break
            }
        }
        guard var idx = markerEnd else { return nil }

        let bytes = Array(data)
        let count = bytes.count
        // Skip whitespace after `=` and verify JSON object begins immediately with `{` (0x7B)
        while idx < count && (bytes[idx] == 0x20 || bytes[idx] == 0x09 || bytes[idx] == 0x0A || bytes[idx] == 0x0D) {
            idx += 1
        }
        guard idx < count, bytes[idx] == 0x7B else { return nil }
        let braceStart = idx

        var depth = 0
        var inString = false
        var escaped = false

        while idx < count {
            let b = bytes[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if b == 0x5C { // '\'
                    escaped = true
                } else if b == 0x22 { // '"'
                    inString = false
                }
            } else {
                if b == 0x22 { // '"'
                    inString = true
                } else if b == 0x7B { // '{'
                    depth += 1
                } else if b == 0x7D { // '}'
                    depth -= 1
                    if depth == 0 {
                        return Data(bytes[braceStart...idx])
                    }
                }
            }
            idx += 1
        }
        return nil
    }

    private static func extractFromNode(
        _ node: Any,
        baseWatch: String,
        playlistTitle: inout String,
        tracks: inout [PlaylistTrack],
        seenIds: inout Set<String>
    ) {
        if let dict = node as? [String: Any] {
            if let meta = dict["playlistMetadataRenderer"] as? [String: Any],
               let t = meta["title"] as? String, !t.isEmpty {
                playlistTitle = t
            }

            if let renderer = dict["playlistVideoRenderer"] as? [String: Any],
               let videoId = renderer["videoId"] as? String,
               !videoId.isEmpty,
               !seenIds.contains(videoId) {
                let playable = (renderer["isPlayable"] as? Bool) ?? true
                if playable {
                    let title = extractText(from: renderer["title"]) ?? videoId
                    seenIds.insert(videoId)
                    tracks.append(PlaylistTrack(title: title, url: baseWatch + videoId))
                }
                return
            }

            for key in dict.keys.sorted() {
                if let value = dict[key] {
                    extractFromNode(value, baseWatch: baseWatch, playlistTitle: &playlistTitle, tracks: &tracks, seenIds: &seenIds)
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                extractFromNode(item, baseWatch: baseWatch, playlistTitle: &playlistTitle, tracks: &tracks, seenIds: &seenIds)
            }
        }
    }

    private static func extractText(from obj: Any?) -> String? {
        guard let dict = obj as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String, !simple.isEmpty {
            return simple
        }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty { return joined }
        }
        return nil
    }
}
