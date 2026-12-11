import Foundation

enum KongMixSearchService {
    private static let searchURL = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!
    private static let browseURL = URL(string: "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false")!
    private static let webUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
    private static let clientVersion = "2.20260101.00.00"

    static func extractVideoId(from raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if isValidVideoId(s) { return s }
        guard let url = URL(string: s), let host = url.host?.lowercased() else { return nil }
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            let candidate = url.pathComponents.dropFirst().first ?? ""
            return isValidVideoId(candidate) ? candidate : nil
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               isValidVideoId(v) {
                return v
            }
            let parts = url.pathComponents.filter { $0 != "/" }
            if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0].lowercased()),
               isValidVideoId(parts[1]) {
                return parts[1]
            }
        }
        return nil
    }

    private static func isValidVideoId(_ id: String) -> Bool {
        id.count == 11 && id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
    }

    static func search(query: String) async throws -> [MixTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]],
            "query": trimmed
        ]
        let root = try await postJSON(url: searchURL, body: body)
        var out: [MixTrack] = []
        var seen = Set<String>()
        collectVideos(from: root, into: &out, seen: &seen)
        return out.filter { !$0.isPlaylist }
    }

    static func fetchBrowseFeed(browseId: String) async throws -> [MixTrack] {
        guard let authHeaders = await KongMixAuthService.shared.buildAuthHeaders(),
              let cookieHeader = await KongMixAuthService.shared.buildCookieHeader() else {
            throw URLError(.userAuthenticationRequired)
        }
        let body: [String: Any] = [
            "browseId": browseId,
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]]
        ]
        var out: [MixTrack] = []
        var seen = Set<String>()
        if let root = try? await postJSON(url: browseURL, body: body, extraHeaders: authHeaders) {
            collectVideos(from: root, into: &out, seen: &seen)
        }
        if out.isEmpty {
            let fallbackURL: String
            switch browseId {
            case "FEhistory": fallbackURL = "https://www.youtube.com/feed/history"
            case "VLLL": fallbackURL = "https://www.youtube.com/playlist?list=LL"
            default: fallbackURL = "https://www.youtube.com/"
            }
            if let url = URL(string: fallbackURL),
               let root = await fetchAuthenticatedPageData(url: url, cookieHeader: cookieHeader) {
                collectVideos(from: root, into: &out, seen: &seen)
            }
        }
        return out.filter { !$0.isPlaylist }
    }

    private static func postJSON(url: URL, body: [String: Any], extraHeaders: [String: String]? = nil) async throws -> Any {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        if extraHeaders?["Cookie"] != nil { req.httpShouldHandleCookies = false }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")
        req.setValue("th-TH,th;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let extraHeaders {
            for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func fetchAuthenticatedPageData(url: URL, cookieHeader: String) async -> Any? {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 14
        req.httpShouldHandleCookies = false
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")
        req.setValue("th-TH,th;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let jsonStr = extractYtInitialDataJSON(from: html),
              let jsonData = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) else {
            return nil
        }
        return obj
    }

    private static func extractYtInitialDataJSON(from html: String) -> String? {
        let markers = ["var ytInitialData = ", "window[\"ytInitialData\"] = ", "ytInitialData = "]
        var startIdx: String.Index?
        for marker in markers {
            if let range = html.range(of: marker) {
                startIdx = range.upperBound
                break
            }
        }
        guard var idx = startIdx else { return nil }
        while idx < html.endIndex && html[idx] != "{" { idx = html.index(after: idx) }
        guard idx < html.endIndex else { return nil }
        let openStart = idx
        var depth = 0
        var inString = false
        var escaped = false
        while idx < html.endIndex {
            let ch = html[idx]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
            } else {
                if ch == "\"" { inString = true }
                else if ch == "{" { depth += 1 }
                else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[openStart..<html.index(after: idx)])
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    private static func collectVideos(from node: Any, into out: inout [MixTrack], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if dict["adSlotRenderer"] != nil || dict["promotedSparklesWebRenderer"] != nil ||
                dict["promotedVideoRenderer"] != nil || dict["inFeedAdLayoutRenderer"] != nil ||
                dict["reelItemRenderer"] != nil || dict["shortsLockupViewModel"] != nil {
                return
            }
            if let vr = (dict["videoRenderer"] as? [String: Any])
                ?? (dict["compactVideoRenderer"] as? [String: Any])
                ?? (dict["gridVideoRenderer"] as? [String: Any])
                ?? (dict["playlistVideoRenderer"] as? [String: Any])
                ?? (dict["videoWithContextRenderer"] as? [String: Any]),
               let vid = vr["videoId"] as? String, isValidVideoId(vid), !seen.contains(vid),
               let title = extractText(vr["title"]) ?? extractText(vr["headline"]), !title.isEmpty {
                let channel = extractText(vr["ownerText"]) ?? extractText(vr["longBylineText"]) ?? extractText(vr["shortBylineText"]) ?? ""
                let dur = extractText(vr["lengthText"]) ?? ""
                let thumb = extractThumb(vr["thumbnail"]) ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
                seen.insert(vid)
                out.append(MixTrack(id: vid, title: title, channel: channel, durationText: dur, isLive: false, thumbnailUrl: thumb))
                return
            }
            if let lockup = dict["lockupViewModel"] as? [String: Any],
               let item = parseLockup(lockup), !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
                return
            }
            for key in dict.keys.sorted() {
                if let val = dict[key] { collectVideos(from: val, into: &out, seen: &seen) }
            }
        } else if let arr = node as? [Any] {
            for item in arr { collectVideos(from: item, into: &out, seen: &seen) }
        }
    }

    private static func parseLockup(_ lockup: [String: Any]) -> MixTrack? {
        guard let cType = lockup["contentType"] as? String,
              cType == "LOCKUP_CONTENT_TYPE_VIDEO",
              let cid = lockup["contentId"] as? String, isValidVideoId(cid),
              let meta = (lockup["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any],
              let title = (meta["title"] as? [String: Any])?["content"] as? String, !title.isEmpty else {
            return nil
        }
        var ch = ""
        if let rows = ((meta["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any])?["metadataRows"] as? [[String: Any]],
           let parts = rows.first?["metadataParts"] as? [[String: Any]],
           let c = (parts.first?["text"] as? [String: Any])?["content"] as? String {
            ch = c
        }
        let thumb = findLockupThumb(lockup["contentImage"])
        return MixTrack(id: cid, title: title, channel: ch, durationText: "", isLive: false, thumbnailUrl: thumb ?? "https://i.ytimg.com/vi/\(cid)/hqdefault.jpg")
    }

    private static func findLockupThumb(_ node: Any?) -> String? {
        guard let node else { return nil }
        if let dict = node as? [String: Any] {
            if let sources = dict["sources"] as? [[String: Any]], let u = sources.last?["url"] as? String, u.hasPrefix("http") {
                return u
            }
            for k in dict.keys.sorted() {
                if let hit = findLockupThumb(dict[k]) { return hit }
            }
        } else if let arr = node as? [Any] {
            for item in arr { if let hit = findLockupThumb(item) { return hit } }
        }
        return nil
    }

    private static func extractText(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let s = dict["simpleText"] as? String, !s.isEmpty { return s }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private static func extractThumb(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any],
              let list = dict["thumbnails"] as? [[String: Any]],
              let raw = list.last?["url"] as? String else { return nil }
        return raw.hasPrefix("//") ? "https:\(raw)" : raw
    }
}
