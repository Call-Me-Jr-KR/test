import Foundation

enum YouTubeSearchService {
    private static let searchURL = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!
    private static let nextURL = URL(string: "https://www.youtube.com/youtubei/v1/next?prettyPrint=false")!
    private static let browseURL = URL(string: "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false")!
    private static let webUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
    private static let clientVersion = "2.20260101.00.00"

    // MARK: - URL Parsing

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

    static func extractPlaylistId(from raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: s),
              let host = url.host?.lowercased(),
              (host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" || host.hasSuffix(".youtu.be")),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let list = comps.queryItems?.first(where: { $0.name == "list" })?.value,
              list.count >= 10 else {
            return nil
        }
        return list
    }

    private static func isValidVideoId(_ id: String) -> Bool {
        id.count == 11 && id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
    }

    // MARK: - Search / Autocomplete / Related / Playlist

    static func search(query: String) async throws -> [VideoTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]],
            "query": trimmed
        ]
        let root = try await postJSON(url: searchURL, body: body)
        var out: [VideoTrack] = []
        var seen = Set<String>()
        collectVideos(from: root, into: &out, seen: &seen)
        return out
    }

    static func fetchSuggestions(query: String) async -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var comps = URLComponents(string: "https://suggestqueries.google.com/complete/search")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "firefox"),
            URLQueryItem(name: "ds", value: "yt"),
            URLQueryItem(name: "hl", value: "th"),
            URLQueryItem(name: "q", value: trimmed)
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
              arr.count >= 2,
              let list = arr[1] as? [String] else {
            return []
        }
        return Array(list.prefix(6))
    }

    static func fetchRelated(videoId: String) async -> [VideoTrack] {
        guard isValidVideoId(videoId) else { return [] }
        let body: [String: Any] = [
            "videoId": videoId,
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]]
        ]
        guard let root = try? await postJSON(url: nextURL, body: body) else { return [] }
        var out: [VideoTrack] = []
        var seen: Set<String> = [videoId]
        collectVideos(from: root, into: &out, seen: &seen)
        return Array(out.filter { !$0.isPlaylist }.prefix(20))
    }

    static func fetchPlaylistTracks(playlistId: String, initialVideoId: String? = nil) async -> (title: String, tracks: [VideoTrack]) {
        let authHeaders = await YouTubeAuthService.shared.buildAuthHeaders()
        var body: [String: Any] = [
            "playlistId": playlistId,
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]]
        ]
        if let vid = initialVideoId, isValidVideoId(vid) {
            body["videoId"] = vid
        }
        var title = "YouTube Playlist"
        var tracks: [VideoTrack] = []
        var seen = Set<String>()
        if let root = try? await postJSON(url: nextURL, body: body, extraHeaders: authHeaders) {
            collectPlaylistVideos(from: root, title: &title, tracks: &tracks, seen: &seen)
        }
        // Fallback 1: Innertube /browse VL<playlistId> (supports private playlists, Liked Videos "LL", Watch Later "WL")
        if tracks.isEmpty {
            let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
            let bBody: [String: Any] = [
                "browseId": browseId,
                "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": "th", "gl": "TH"]]
            ]
            if let root = try? await postJSON(url: browseURL, body: bBody, extraHeaders: authHeaders) {
                collectVideos(from: root, into: &tracks, seen: &seen)
                tracks = tracks.filter { !$0.isPlaylist }
            }
        }
        // Fallback 2: Authenticated HTML GET https://www.youtube.com/playlist?list=<playlistId> -> ytInitialData
        if tracks.isEmpty, let cookie = await YouTubeAuthService.shared.buildCookieHeader(),
           let pageURL = URL(string: "https://www.youtube.com/playlist?list=\(playlistId)"),
           let root = await fetchAuthenticatedPageData(url: pageURL, cookieHeader: cookie) {
            collectVideos(from: root, into: &tracks, seen: &seen)
            tracks = tracks.filter { !$0.isPlaylist }
        }
        return (title, tracks)
    }

    // MARK: - Authenticated Personalized Feeds (Home / History / Liked / Library)

    /// Fetches personalized YouTube feeds using the user's logged-in Google/YouTube session:
    /// - "FEwhat_to_watch": Personalized Home recommendations
    /// - "FEhistory": Cross-device YouTube watch/listen history
    /// - "VLLL": Liked videos & songs
    /// - "FElibrary": User's YouTube playlists & library
    static func fetchBrowseFeed(browseId: String) async throws -> [VideoTrack] {
        guard let authHeaders = await YouTubeAuthService.shared.buildAuthHeaders(),
              let cookieHeader = await YouTubeAuthService.shared.buildCookieHeader() else {
            throw URLError(.userAuthenticationRequired)
        }

        // 1. Try authenticated Innertube /youtubei/v1/browse (with full SAPISID/1P/3P hashes + httpShouldHandleCookies=false)
        let candidateBrowseIds: [String] = (browseId == "FElibrary")
            ? ["FEplaylist_aggregation", "FElibrary"]
            : [browseId]

        var out: [VideoTrack] = []
        var seen = Set<String>()

        for bid in candidateBrowseIds {
            let body: [String: Any] = [
                "browseId": bid,
                "context": [
                    "client": [
                        "clientName": "WEB",
                        "clientVersion": clientVersion,
                        "hl": "th",
                        "gl": "TH"
                    ]
                ]
            ]
            if let root = try? await postJSON(url: browseURL, body: body, extraHeaders: authHeaders) {
                collectVideos(from: root, into: &out, seen: &seen)
            }
            if !out.isEmpty { break }
        }

        // 2. Bulletproof fallback: Authenticated HTML GET -> parse ytInitialData directly!
        //    Works even for Brand Accounts / X-Goog-PageId / strict SAPISIDHASH checks because GET uses pure session cookies.
        if out.isEmpty {
            let fallbackURLs: [String]
            switch browseId {
            case "FEsubscriptions":
                fallbackURLs = ["https://www.youtube.com/feed/subscriptions"]
            case "FEhistory":
                fallbackURLs = ["https://www.youtube.com/feed/history"]
            case "VLLL":
                fallbackURLs = ["https://www.youtube.com/playlist?list=LL"]
            case "VLWL":
                fallbackURLs = ["https://www.youtube.com/playlist?list=WL"]
            case "FElibrary":
                fallbackURLs = ["https://www.youtube.com/feed/playlists", "https://www.youtube.com/feed/you"]
            default:
                fallbackURLs = ["https://www.youtube.com/"]
            }
            for rawUrl in fallbackURLs {
                if let url = URL(string: rawUrl),
                   let root = await fetchAuthenticatedPageData(url: url, cookieHeader: cookieHeader) {
                    collectVideos(from: root, into: &out, seen: &seen)
                }
                if !out.isEmpty { break }
            }
        }

        if browseId == "FElibrary" {
            let playlists = out.filter { $0.isPlaylist }
            let videos = out.filter { !$0.isPlaylist }
            return playlists + videos
        }
        return out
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
        while idx < html.endIndex && html[idx] != "{" {
            idx = html.index(after: idx)
        }
        guard idx < html.endIndex else { return nil }

        let openStart = idx
        var depth = 0
        var inString = false
        var escaped = false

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
                        let end = html.index(after: idx)
                        return String(html[openStart..<end])
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    /// Guest fallback "For You" feed built strictly from the user's own local listening history (no generic hit presets)
    static func fetchLocalPersonalizedFeed(recentTracks: [VideoTrack]) async -> [VideoTrack] {
        let seeds = Array(recentTracks.filter { !$0.isPlaylist }.prefix(3))
        guard !seeds.isEmpty else {
            return []
        }
        var out: [VideoTrack] = []
        var seen = Set(seeds.map(\.id))
        for seed in seeds {
            let related = await fetchRelated(videoId: seed.id)
            for item in related where !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
            }
            if out.count >= 25 { break }
        }
        return out
    }

    // MARK: - SponsorBlock Segments

    struct SponsorSegment: Equatable {
        let id: String
        let startTime: Double
        let endTime: Double
        let category: String

        var thaiLabel: String {
            switch category {
            case "sponsor": return "ช่วงสปอนเซอร์"
            case "music_offtopic": return "ช่วงพูดนอกเรื่องใน MV"
            case "intro": return "ช่วงอินโทร"
            case "outro": return "ช่วงท้ายคลิป"
            case "selfpromo": return "ช่วงโปรโมท"
            default: return "ช่วงนอกเรื่อง"
            }
        }
    }

    static func fetchSponsorSegments(videoId: String) async -> [SponsorSegment] {
        guard isValidVideoId(videoId) else { return [] }
        var comps = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments")
        comps?.queryItems = [
            URLQueryItem(name: "videoID", value: videoId),
            URLQueryItem(name: "categories", value: "[\"sponsor\",\"music_offtopic\",\"intro\",\"outro\",\"selfpromo\"]")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue("KONG_TUBE-iOS/3.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { entry -> SponsorSegment? in
            guard let seg = entry["segment"] as? [Double], seg.count == 2,
                  let cat = entry["category"] as? String,
                  seg[0].isFinite, seg[1].isFinite, seg[1] - seg[0] >= 1.5 else { return nil }
            let uuid = (entry["UUID"] as? String) ?? "\(cat)_\(Int(seg[0]))_\(Int(seg[1]))"
            return SponsorSegment(id: uuid, startTime: seg[0], endTime: seg[1], category: cat)
        }.sorted { $0.startTime < $1.startTime }
    }

    // MARK: - HTTP & Recursive JSON Parsing

    private static func postJSON(url: URL, body: [String: Any], extraHeaders: [String: String]? = nil) async throws -> Any {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        if extraHeaders?["Cookie"] != nil {
            // CRITICAL: prevent URLSession.shared from overwriting our manual Cookie header with guest cookies!
            req.httpShouldHandleCookies = false
        }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUA, forHTTPHeaderField: "User-Agent")
        req.setValue("th-TH,th;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let extraHeaders {
            for (k, v) in extraHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func collectVideos(from node: Any, into out: inout [VideoTrack], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if dict["adSlotRenderer"] != nil || dict["promotedSparklesWebRenderer"] != nil ||
                dict["promotedSparklesTextSearchRenderer"] != nil || dict["promotedVideoRenderer"] != nil ||
                dict["inFeedAdLayoutRenderer"] != nil || dict["searchPyvRenderer"] != nil ||
                dict["compactPromotedVideoRenderer"] != nil || dict["bannerPromoRenderer"] != nil ||
                dict["statementBannerRenderer"] != nil || dict["displayAdRenderer"] != nil ||
                dict["brandVideoSingletonRenderer"] != nil || dict["videoDisplayFullButtonedAdRenderer"] != nil ||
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
                let views = extractText(vr["shortViewCountText"]) ?? ""
                let isLive = dur.isEmpty && (views.contains("ดูอยู่") || views.lowercased().contains("watching"))
                let thumb = extractThumb(vr["thumbnail"]) ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
                seen.insert(vid)
                out.append(VideoTrack(id: vid, title: title, channel: channel, durationText: isLive ? "LIVE" : dur, isLive: isLive, thumbnailUrl: thumb))
                return
            }
            if let pr = (dict["playlistRenderer"] as? [String: Any])
                ?? (dict["gridPlaylistRenderer"] as? [String: Any])
                ?? (dict["compactPlaylistRenderer"] as? [String: Any])
                ?? (dict["radioRenderer"] as? [String: Any]),
               let pid = pr["playlistId"] as? String, !pid.isEmpty, !seen.contains("pl_\(pid)"),
               let title = extractText(pr["title"]), !title.isEmpty {
                let ch = extractText(pr["shortBylineText"]) ?? extractText(pr["longBylineText"]) ?? "YouTube Playlist"
                let thumb = extractThumb(pr["thumbnail"]) ?? extractThumb((pr["thumbnails"] as? [[String: Any]])?.first) ?? ""
                seen.insert("pl_\(pid)")
                out.append(VideoTrack(id: "pl_\(pid)", title: title, channel: ch, durationText: "Playlist", isLive: false, thumbnailUrl: thumb, playlistId: pid))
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

    private static func parseLockup(_ lockup: [String: Any]) -> VideoTrack? {
        guard let cType = lockup["contentType"] as? String,
              let cid = lockup["contentId"] as? String, !cid.isEmpty,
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
        if cType == "LOCKUP_CONTENT_TYPE_PLAYLIST" || cType == "LOCKUP_CONTENT_TYPE_MIX" || cType == "LOCKUP_CONTENT_TYPE_STATION" {
            return VideoTrack(id: "pl_\(cid)", title: title, channel: ch.isEmpty ? "YouTube Playlist" : ch, durationText: "Playlist", isLive: false, thumbnailUrl: thumb ?? "", playlistId: cid)
        }
        guard cType == "LOCKUP_CONTENT_TYPE_VIDEO", isValidVideoId(cid) else { return nil }
        return VideoTrack(id: cid, title: title, channel: ch, durationText: "", isLive: false, thumbnailUrl: thumb ?? "https://i.ytimg.com/vi/\(cid)/hqdefault.jpg")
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

    private static func collectPlaylistVideos(from node: Any, title: inout String, tracks: inout [VideoTrack], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let pl = dict["playlist"] as? [String: Any], let t = pl["title"] as? String, !t.isEmpty {
                title = t
            }
            if let v = dict["playlistPanelVideoRenderer"] as? [String: Any],
               let vid = v["videoId"] as? String, isValidVideoId(vid), !seen.contains(vid) {
                let t = extractText(v["title"]) ?? vid
                let ch = extractText(v["shortBylineText"]) ?? extractText(v["longBylineText"]) ?? ""
                let dur = extractText(v["lengthText"]) ?? ""
                let thumb = extractThumb(v["thumbnail"]) ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
                seen.insert(vid)
                tracks.append(VideoTrack(id: vid, title: t, channel: ch, durationText: dur, isLive: false, thumbnailUrl: thumb))
                return
            }
            for k in dict.keys.sorted() {
                if let val = dict[k] { collectPlaylistVideos(from: val, title: &title, tracks: &tracks, seen: &seen) }
            }
        } else if let arr = node as? [Any] {
            for item in arr { collectPlaylistVideos(from: item, title: &title, tracks: &tracks, seen: &seen) }
        }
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
