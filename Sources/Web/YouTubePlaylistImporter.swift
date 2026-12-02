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
        guard let fetchUrl = URL(string: "https://www.youtube.com/playlist?list=\(listId)&hl=en") else {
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
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw YouTubeImportError.fetchFailed
        }

        guard let jsonString = extractInitialDataJSON(from: html),
              let jsonData = jsonString.data(using: .utf8),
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

    private static func extractListId(from input: String) -> String? {
        if let url = URL(string: input),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let list = comps.queryItems?.first(where: { $0.name == "list" })?.value,
           !list.isEmpty {
            return list
        }
        // Fallback: user pasted raw playlist ID (e.g. PL..., OLAK5uy_...)
        if !input.contains(" "), !input.contains("/"), input.count >= 12 {
            return input
        }
        return nil
    }

    private static func extractInitialDataJSON(from html: String) -> String? {
        let markers = [
            "var ytInitialData = ",
            "window[\"ytInitialData\"] = ",
            "ytInitialData = "
        ]
        var startIdx: String.Index?
        for marker in markers {
            if let range = html.range(of: marker) {
                startIdx = range.upperBound
                break
            }
        }
        guard let jsonStart = startIdx,
              let braceStart = html[jsonStart...].firstIndex(of: "{") else {
            return nil
        }

        // Balanced brace scan respecting JSON string quotes & escapes
        var depth = 0
        var inString = false
        var escaped = false
        var idx = braceStart

        while idx < html.endIndex {
            let ch = html[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[braceStart...idx])
                    }
                }
            }
            idx = html.index(after: idx)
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
                let title = extractText(from: renderer["title"]) ?? videoId
                seenIds.insert(videoId)
                tracks.append(PlaylistTrack(title: title, url: baseWatch + videoId))
            }

            for value in dict.values {
                extractFromNode(value, baseWatch: baseWatch, playlistTitle: &playlistTitle, tracks: &tracks, seenIds: &seenIds)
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
