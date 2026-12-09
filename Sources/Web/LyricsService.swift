import Foundation

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let timeSeconds: Double?
    let text: String
}

struct FetchedLyrics: Equatable {
    let trackName: String
    let artistName: String
    let lines: [LyricLine]
    let isSynced: Bool
    let plainText: String
}

enum LyricsService {
    /// Cleans typical YouTube MV suffixes/brackets so LRCLIB search hits accurately for Thai & international songs.
    static func cleanSearchQuery(title: String, channel: String) -> String {
        var s = title
        let bracketPatterns = [
            "\\([^)]*(official|mv|music video|lyric|audio|live|hd|4k|ver\\.|version|feat\\.|ft\\.|prod\\.|visualizer|ost)[^)]*\\)",
            "\\[[^\\]]*(official|mv|music video|lyric|audio|live|hd|4k|ver\\.|version|feat\\.|ft\\.|prod\\.|visualizer|ost)[^\\]]*\\]",
            "【[^】]*】",
            "「[^」]*」"
        ]
        for pat in bracketPatterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: " ")
            }
        }
        // Strip trailing pipe metadata (e.g. "Song Name - Artist | Official MV")
        if let pipeIdx = s.firstIndex(of: "|") {
            let prefix = String(s[..<pipeIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.count >= 3 { s = prefix }
        }
        s = s.replacingOccurrences(of: "Official MV", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Official Music Video", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Official Audio", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Official Lyric Video", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
        s = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")

        let cleanChannel = channel
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Official", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Append channel name only if title doesn't already contain artist separator
        if !cleanChannel.isEmpty,
           !s.contains(" - "),
           !s.contains(" — "),
           !s.lowercased().contains(cleanChannel.lowercased()),
           cleanChannel.lowercased() != "youtube" {
            return "\(s) \(cleanChannel)".trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fetchLyrics(title: String, artist: String, durationSeconds: Double) async -> FetchedLyrics? {
        let primaryQuery = cleanSearchQuery(title: title, channel: artist)
        guard !primaryQuery.isEmpty else { return nil }

        if let hit = await queryLRCLIB(query: primaryQuery, targetDuration: durationSeconds) {
            return hit
        }

        // Fallback: try just the first segment before "-" / "—" if combined query missed
        let stripped = primaryQuery
            .components(separatedBy: CharacterSet(charactersIn: "-—"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !stripped.isEmpty && stripped.caseInsensitiveCompare(primaryQuery) != .orderedSame {
            return await queryLRCLIB(query: stripped, targetDuration: durationSeconds)
        }
        return nil
    }

    private static func queryLRCLIB(query: String, targetDuration: Double) async -> FetchedLyrics? {
        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("KONG_TUBE-iOS/2.4 (https://github.com/Call-Me-Jr-KR/test)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !results.isEmpty else {
            return nil
        }

        // Rank best match: prefer syncedLyrics + closest duration
        let scored: [([String: Any], Double)] = results.compactMap { item in
            let synced = (item["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let plain = (item["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !synced.isEmpty || !plain.isEmpty else { return nil }
            var score: Double = synced.isEmpty ? 10.0 : 50.0
            if targetDuration > 10, let dur = item["duration"] as? Double, dur > 0 {
                let diff = abs(dur - targetDuration)
                score -= min(35.0, diff * 0.5)
            }
            return (item, score)
        }.sorted { $0.1 > $1.1 }

        guard let best = scored.first?.0 else { return nil }
        let trackName = (best["trackName"] as? String) ?? titleFallback(query)
        let artistName = (best["artistName"] as? String) ?? ""
        let syncedRaw = (best["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let plainRaw = (best["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !syncedRaw.isEmpty {
            let parsed = parseLRC(syncedRaw)
            if !parsed.isEmpty {
                let plainJoined = parsed.map { $0.text }.joined(separator: "\n")
                return FetchedLyrics(
                    trackName: trackName,
                    artistName: artistName,
                    lines: parsed,
                    isSynced: true,
                    plainText: plainRaw.isEmpty ? plainJoined : plainRaw
                )
            }
        }

        let plainLines = plainRaw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { LyricLine(id: $0.offset, timeSeconds: nil, text: $0.element) }

        guard !plainLines.isEmpty else { return nil }
        return FetchedLyrics(
            trackName: trackName,
            artistName: artistName,
            lines: plainLines,
            isSynced: false,
            plainText: plainRaw
        )
    }

    private static func titleFallback(_ q: String) -> String { q }

    /// Parses standard `[mm:ss.xx]` LRC format into sorted timed lines.
    static func parseLRC(_ raw: String) -> [LyricLine] {
        guard let regex = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\]", options: []) else {
            return []
        }
        var pairs: [(Double, String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let matches = regex.matches(in: rawLine, options: [], range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            var cleanText = rawLine
            for m in matches.reversed() {
                if let r = Range(m.range, in: cleanText) {
                    cleanText.removeSubrange(r)
                }
            }
            let text = cleanText.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }

            for m in matches {
                guard let minR = Range(m.range(at: 1), in: rawLine),
                      let secR = Range(m.range(at: 2), in: rawLine),
                      let mins = Double(rawLine[minR]),
                      let secs = Double(rawLine[secR]) else { continue }
                var frac: Double = 0
                if m.range(at: 3).location != NSNotFound,
                   let fracR = Range(m.range(at: 3), in: rawLine) {
                    let fracStr = String(rawLine[fracR])
                    if let fVal = Double(fracStr) {
                        frac = fracStr.count == 3 ? (fVal / 1000.0) : (fVal / 100.0)
                    }
                }
                pairs.append((mins * 60.0 + secs + frac, text))
            }
        }
        return pairs
            .sorted { $0.0 < $1.0 }
            .enumerated()
            .map { LyricLine(id: $0.offset, timeSeconds: $0.element.0, text: $0.element.1) }
    }
}
