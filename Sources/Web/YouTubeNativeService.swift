import CryptoKit
import Foundation
import WebKit

enum YouTubeNativeError: LocalizedError {
    case networkFailed
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .networkFailed:
            return "ไม่สามารถเชื่อมต่อ YouTube ได้ โปรดตรวจสอบอินเทอร์เน็ต"
        case .parseFailed:
            return "ไม่สามารถอ่านข้อมูลวิดีโอจาก YouTube ได้"
        }
    }
}

enum YouTubeNativeService {
    private static let searchURL = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!
    private static let nextURL = URL(string: "https://www.youtube.com/youtubei/v1/next?prettyPrint=false")!
    private static let playerURL = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!
    private static let visitorURL = URL(string: "https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false")!

    private actor VisitorCache {
        private var cache: [String: (value: String, fetchedAt: Date)] = [:]
        func get(_ key: String) -> String? {
            guard let entry = cache[key], Date().timeIntervalSince(entry.fetchedAt) < 1800 else { return nil }
            return entry.value
        }
        func set(_ key: String, value: String) {
            cache[key] = (value, Date())
        }
    }
    private static let visitorCache = VisitorCache()

    private static let webUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private struct InnertubeClientSpec {
        let name: String
        let clientId: String
        let version: String
        let userAgent: String
        let extraClientFields: [String: Any]
    }

    private static let builtInClients: [InnertubeClientSpec] = [
        InnertubeClientSpec(
            name: "IOS",
            clientId: "5",
            version: "20.10.4",
            userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            extraClientFields: [
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "18.3.2.22D82"
            ]
        ),
        InnertubeClientSpec(
            name: "ANDROID_VR",
            clientId: "28",
            version: "1.65.10",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            extraClientFields: [
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32
            ]
        ),
        InnertubeClientSpec(
            name: "ANDROID",
            clientId: "3",
            version: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
            extraClientFields: [
                "osName": "Android",
                "osVersion": "14",
                "androidSdkVersion": 34
            ]
        )
    ]

    // MARK: - Extract Video ID from YouTube URL or raw ID

    static func extractVideoId(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Direct 11-char YouTube video ID
        if trimmed.count == 11,
           trimmed.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
            return trimmed
        }

        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased() else { return nil }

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

    private static func isValidPlaylistId(_ id: String) -> Bool {
        id.count >= 10 && id.count <= 128 && id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    }

    static func extractPlaylistId(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed),
           let host = url.host?.lowercased(),
           (host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" || host.hasSuffix(".youtu.be")),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let list = comps.queryItems?.first(where: { $0.name == "list" })?.value,
           isValidPlaylistId(list) {
            return list
        }

        // Raw playlist IDs (PL..., OLAK5uy_..., RD..., UU..., LL...)
        if !trimmed.contains(" "), !trimmed.contains("/"), trimmed.count >= 13, isValidPlaylistId(trimmed),
           (trimmed.hasPrefix("PL") || trimmed.hasPrefix("OLAK5uy_") || trimmed.hasPrefix("RD") || trimmed.hasPrefix("UU") || trimmed.hasPrefix("LL")) {
            return trimmed
        }
        return nil
    }

    // MARK: - Fetch All Tracks of a YouTube Playlist or Mix (via Innertube /next)

    static func fetchPlaylistTracks(
        playlistId: String,
        initialVideoId: String? = nil
    ) async -> (title: String, tracks: [YouTubeVideoItem]) {
        var body: [String: Any] = [
            "playlistId": playlistId,
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "th",
                    "gl": "TH"
                ]
            ]
        ]
        if let vid = initialVideoId, isValidVideoId(vid) {
            body["videoId"] = vid
        }

        if let root = try? await postInnertube(url: nextURL, body: body, userAgent: webUA) {
            var playlistTitle = "YouTube Playlist"
            var tracks: [YouTubeVideoItem] = []
            var seen = Set<String>()
            collectPlaylistPanelVideos(from: root, title: &playlistTitle, tracks: &tracks, seen: &seen)
            if !tracks.isEmpty {
                return (playlistTitle, tracks)
            }
        }

        // Fallback to HTML scraper (YouTubePlaylistImporter)
        if let imported = try? await YouTubePlaylistImporter.importFromUrl("https://www.youtube.com/playlist?list=\(playlistId)") {
            let mapped: [YouTubeVideoItem] = imported.tracks.compactMap { t in
                guard let vid = extractVideoId(from: t.url) else { return nil }
                return YouTubeVideoItem(id: vid, title: t.title, channel: imported.title)
            }
            if !mapped.isEmpty {
                return (imported.title, mapped)
            }
        }

        return ("YouTube Playlist", [])
    }

    private static func collectPlaylistPanelVideos(
        from node: Any,
        title: inout String,
        tracks: inout [YouTubeVideoItem],
        seen: inout Set<String>
    ) {
        if let dict = node as? [String: Any] {
            if let pl = dict["playlist"] as? [String: Any],
               let t = pl["title"] as? String, !t.isEmpty {
                title = t
            }
            if let v = dict["playlistPanelVideoRenderer"] as? [String: Any],
               let videoId = v["videoId"] as? String,
               isValidVideoId(videoId),
               !seen.contains(videoId) {
                let trackTitle = extractText(v["title"]) ?? videoId
                let channel = extractText(v["shortBylineText"]) ?? extractText(v["longBylineText"]) ?? ""
                let duration = extractText(v["lengthText"]) ?? ""
                let thumb = extractThumbnailUrl(v["thumbnail"]) ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
                seen.insert(videoId)
                tracks.append(
                    YouTubeVideoItem(
                        id: videoId,
                        title: trackTitle,
                        channel: channel,
                        durationText: duration,
                        viewCountText: "",
                        isLive: false,
                        thumbnailUrl: thumb
                    )
                )
                return
            }
            for key in dict.keys.sorted() {
                if let value = dict[key] {
                    collectPlaylistPanelVideos(from: value, title: &title, tracks: &tracks, seen: &seen)
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectPlaylistPanelVideos(from: item, title: &title, tracks: &tracks, seen: &seen)
            }
        }
    }

    // MARK: - Search Videos

    static func search(query: String, hideShorts: Bool = false) async throws -> [YouTubeVideoItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "th",
                    "gl": "TH"
                ]
            ],
            "query": trimmed
        ]

        let root = try await postInnertube(url: searchURL, body: body, userAgent: webUA)
        var results: [YouTubeVideoItem] = []
        var seen = Set<String>()
        collectVideos(from: root, into: &results, seen: &seen, hideShorts: hideShorts)
        return results
    }

    // MARK: - Autocomplete Suggestions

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

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
              arr.count >= 2,
              let suggestions = arr[1] as? [String] else {
            return []
        }
        return Array(suggestions.prefix(7))
    }

    // MARK: - Related / Up-Next Queue

    static func fetchRelated(videoId: String, hideShorts: Bool = false) async -> [YouTubeVideoItem] {
        let body: [String: Any] = [
            "videoId": videoId,
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "th",
                    "gl": "TH"
                ]
            ]
        ]

        guard let root = try? await postInnertube(url: nextURL, body: body, userAgent: webUA) else {
            return []
        }

        var results: [YouTubeVideoItem] = []
        var seen: Set<String> = [videoId]
        collectVideos(from: root, into: &results, seen: &seen, hideShorts: hideShorts)
        return Array(results.prefix(20))
    }

    private static func resolveClientId(for client: OTAInnertubeClient) -> String {
        if let cid = client.clientId, !cid.isEmpty { return cid }
        switch client.clientName.uppercased() {
        case "ANDROID_VR": return "28"
        case "ANDROID": return "3"
        case "ANDROID_TESTSUITE": return "30"
        case "IOS_MUSIC": return "26"
        case "TVHTML5": return "7"
        case "TVHTML5_SIMPLY_EMBEDDED_PLAYER": return "85"
        case "MWEB": return "2"
        case "WEB": return "1"
        default: return "5" // IOS
        }
    }

    private static func buildDeduplicatedSpecs(
        otaClients: [OTAInnertubeClient]?,
        preferAndroidVR: Bool
    ) -> [InnertubeClientSpec] {
        var raw: [InnertubeClientSpec] = []
        // Always prioritize OTA clients first so remote hotfixes take immediate effect
        for c in (otaClients ?? []) where !c.clientName.isEmpty && !c.clientVersion.isEmpty {
            var extras: [String: Any] = [:]
            if let make = c.deviceMake { extras["deviceMake"] = make }
            if let model = c.deviceModel { extras["deviceModel"] = model }
            if let os = c.osName { extras["osName"] = os }
            if let osVer = c.osVersion { extras["osVersion"] = osVer }
            if let sdk = c.androidSdkVersion { extras["androidSdkVersion"] = sdk }
            raw.append(
                InnertubeClientSpec(
                    name: c.clientName,
                    clientId: resolveClientId(for: c),
                    version: c.clientVersion,
                    userAgent: c.userAgent ?? webUA,
                    extraClientFields: extras
                )
            )
        }
        raw.append(contentsOf: builtInClients)

        var seen = Set<String>()
        var deduped: [InnertubeClientSpec] = []
        for s in raw {
            let key = "\(s.name)|\(s.version)"
            if !seen.contains(key) {
                seen.insert(key)
                deduped.append(s)
            }
        }
        if preferAndroidVR {
            let vr = deduped.filter { $0.name == "ANDROID_VR" }
            let others = deduped.filter { $0.name != "ANDROID_VR" }
            return vr + others
        }
        return deduped
    }

    // MARK: - Direct Stream Extraction (AVPlayer) with Multi-Client + VisitorData + Fast 403 Probe

    static func extractStream(
        videoId: String,
        otaClients: [OTAInnertubeClient]? = nil,
        preferAndroidVR: Bool = false,
        requireVideo: Bool = false,
        excludingClients: Set<String> = [],
        webAuthHeaders: [String: String]? = nil
    ) async -> ExtractedStream? {
        let specs = buildDeduplicatedSpecs(otaClients: otaClients, preferAndroidVR: preferAndroidVR)
            .filter { !excludingClients.contains($0.name) }
        var firstAudioOnlyMatch: ExtractedStream? = nil

        for spec in specs {
            guard let extracted = await requestPlayerStream(videoId: videoId, spec: spec, authHeaders: webAuthHeaders) else {
                continue
            }

            // Live streams use HLS directly
            if extracted.isLive {
                return extracted
            }

            if requireVideo {
                // Video HD mode: verify HLS or muxed MP4 isn't 403-blocked
                var validHls: URL? = nil
                if let hls = extracted.hlsUrl, await isHLSPlayable(hls, userAgent: extracted.userAgent) {
                    validHls = hls
                }
                var validMux: URL? = nil
                if validHls == nil, let mux = extracted.muxedVideoUrl,
                   await isStreamPlayableBeyond1MB(mux, userAgent: extracted.userAgent) {
                    validMux = mux
                }
                if validHls != nil || validMux != nil {
                    return ExtractedStream(
                        videoId: extracted.videoId,
                        title: extracted.title,
                        channel: extracted.channel,
                        durationSeconds: extracted.durationSeconds,
                        isLive: extracted.isLive,
                        hlsUrl: validHls,
                        audioUrl: extracted.audioUrl,
                        muxedVideoUrl: validMux,
                        adaptiveVideoUrl: extracted.adaptiveVideoUrl,
                        userAgent: extracted.userAgent,
                        sourceClient: extracted.sourceClient
                    )
                }
                if firstAudioOnlyMatch == nil, let aUrl = extracted.audioUrl,
                   await isStreamPlayableBeyond1MB(aUrl, userAgent: extracted.userAgent) {
                    firstAudioOnlyMatch = extracted
                }
            } else {
                // Audio-Only mode: check M4A first; if PO-token 403s at 1MB+, fall back to verified HLS or muxed MP4!
                var validAudio: URL? = nil
                if let aUrl = extracted.audioUrl,
                   await isStreamPlayableBeyond1MB(aUrl, userAgent: extracted.userAgent) {
                    validAudio = aUrl
                }
                var validHls: URL? = nil
                if validAudio == nil, let hls = extracted.hlsUrl,
                   await isHLSPlayable(hls, userAgent: extracted.userAgent) {
                    validHls = hls
                }
                var validMux: URL? = nil
                if validAudio == nil && validHls == nil, let mux = extracted.muxedVideoUrl,
                   await isStreamPlayableBeyond1MB(mux, userAgent: extracted.userAgent) {
                    validMux = mux
                }
                if validAudio != nil || validHls != nil || validMux != nil {
                    return ExtractedStream(
                        videoId: extracted.videoId,
                        title: extracted.title,
                        channel: extracted.channel,
                        durationSeconds: extracted.durationSeconds,
                        isLive: extracted.isLive,
                        hlsUrl: validHls,
                        audioUrl: validAudio,
                        muxedVideoUrl: validMux,
                        adaptiveVideoUrl: extracted.adaptiveVideoUrl,
                        userAgent: extracted.userAgent,
                        sourceClient: extracted.sourceClient
                    )
                }
            }
        }
        return firstAudioOnlyMatch
    }

    /// Fast ~150ms probe at 1MB byte offset via URLSession.bytes (headers only, 0 body RAM).
    /// YouTube PO-token-blocked streams return 206 for bytes=0-1 but 403 at >=1MB;
    /// valid streams return 206 (or 416 if shorter than 1MB).
    private static func isStreamPlayableBeyond1MB(_ url: URL, userAgent: String) async -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 5
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=1048576-1049599", forHTTPHeaderField: "Range")
        if let (_, resp) = try? await URLSession.shared.bytes(for: req),
           let http = resp as? HTTPURLResponse {
            if http.statusCode == 200 || http.statusCode == 206 {
                return true
            }
            if http.statusCode == 416 {
                // File is smaller than 1MB — verify start of file is also allowed (not 403)
                var startReq = URLRequest(url: url)
                startReq.httpMethod = "GET"
                startReq.timeoutInterval = 5
                startReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                startReq.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
                if let (_, sResp) = try? await URLSession.shared.bytes(for: startReq),
                   let sHttp = sResp as? HTTPURLResponse {
                    return sHttp.statusCode == 200 || sHttp.statusCode == 206
                }
            }
            return false
        }
        return false
    }

    private static func isHLSPlayable(_ url: URL, userAgent: String) async -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 5
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let (_, resp) = try? await URLSession.shared.bytes(for: req),
           let http = resp as? HTTPURLResponse {
            return (200...299).contains(http.statusCode)
        }
        return false
    }

    private static func fetchVisitorData(for spec: InnertubeClientSpec) async -> String? {
        if let cached = await visitorCache.get(spec.name) {
            return cached
        }
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": spec.name,
                    "clientVersion": spec.version,
                    "hl": "th",
                    "gl": "TH"
                ]
            ]
        ]
        let headers: [String: String] = [
            "X-YouTube-Client-Name": spec.clientId,
            "X-YouTube-Client-Version": spec.version
        ]
        guard let root = try? await postInnertube(
            url: visitorURL,
            body: body,
            userAgent: spec.userAgent,
            extraHeaders: headers
        ) as? [String: Any],
              let ctx = root["responseContext"] as? [String: Any],
              let vd = ctx["visitorData"] as? String,
              !vd.isEmpty else {
            return nil
        }
        await visitorCache.set(spec.name, value: vd)
        return vd
    }

    /// Reads active YouTube cookies from the built-in WKWebView session (if the user opted in & signed in
    /// inside the Browser tab) and generates YouTube's standard `SAPISIDHASH` authorization header to
    /// unlock restricted/403 tracks without requiring external login screens.
    @MainActor
    static func fetchWebViewYouTubeAuthHeaders() async -> [String: String]? {
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { list in
                cont.resume(returning: list)
            }
        }
        let now = Date()
        let ytCookies = cookies.filter { c in
            if let exp = c.expiresDate, exp < now { return false }
            let dom = c.domain.lowercased()
            return dom == "youtube.com" || dom.hasSuffix(".youtube.com")
        }
        guard !ytCookies.isEmpty else { return nil }
        guard let sapisid = ytCookies.first(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" })?.value,
              !sapisid.isEmpty,
              let cookieHeader = HTTPCookie.requestHeaderFields(with: ytCookies)["Cookie"],
              !cookieHeader.isEmpty else {
            return nil
        }

        let origin = "https://www.youtube.com"
        let ts = Int(Date().timeIntervalSince1970)
        let payload = "\(ts) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(payload.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()

        return [
            "Cookie": cookieHeader,
            "Origin": origin,
            "Referer": "\(origin)/",
            "Authorization": "SAPISIDHASH \(ts)_\(hex)"
        ]
    }

    @MainActor
    static func hasSignedInWebYouTubeSession() async -> Bool {
        await fetchWebViewYouTubeAuthHeaders() != nil
    }

    /// Tries Innertube clients (OTA first, preferring ANDROID_VR/ANDROID for direct 200 OK downloads),
    /// probes URLs using streaming headers (`URLSession.bytes`) without buffering bodies into RAM,
    /// and optionally retries with the user's built-in Browser YouTube session if direct clients hit HTTP 403.
    static func extractVerifiedDownloadStream(
        videoId: String,
        wantVideo: Bool,
        otaClients: [OTAInnertubeClient]? = nil,
        webAuthHeaders: [String: String]? = nil
    ) async -> ExtractedStream? {
        let specs = buildDeduplicatedSpecs(otaClients: otaClients, preferAndroidVR: true)

        var unverifiedFallback: ExtractedStream? = nil
        var bestHlsFallback: (url: URL, stream: ExtractedStream)? = nil
        let authAttempts: [[String: String]?] = (webAuthHeaders != nil) ? [nil, webAuthHeaders] : [nil]

        for auth in authAttempts {
            for spec in specs {
                guard let extracted = await requestPlayerStream(videoId: videoId, spec: spec, authHeaders: auth) else { continue }
                if unverifiedFallback == nil { unverifiedFallback = extracted }
                if bestHlsFallback == nil, let hls = extracted.hlsUrl {
                    bestHlsFallback = (hls, extracted)
                }

                if wantVideo {
                    var validMux: URL? = nil
                    if let mux = extracted.muxedVideoUrl,
                       await isDownloadableURL(mux, userAgent: extracted.userAgent) {
                        validMux = mux
                    }
                    var validAdaptV: URL? = nil
                    var validAdaptA: URL? = nil
                    if validMux == nil, let vUrl = extracted.adaptiveVideoUrl, let aUrl = extracted.audioUrl,
                       await isDownloadableURL(vUrl, userAgent: extracted.userAgent),
                       await isDownloadableURL(aUrl, userAgent: extracted.userAgent) {
                        validAdaptV = vUrl
                        validAdaptA = aUrl
                    }
                    var validHls: URL? = nil
                    if validMux == nil && validAdaptV == nil,
                       let hls = extracted.hlsUrl,
                       await isDownloadableURL(hls, userAgent: extracted.userAgent) {
                        validHls = hls
                    }

                    if validMux != nil || (validAdaptV != nil && validAdaptA != nil) || validHls != nil {
                        return ExtractedStream(
                            videoId: extracted.videoId,
                            title: extracted.title,
                            channel: extracted.channel,
                            durationSeconds: extracted.durationSeconds,
                            isLive: extracted.isLive,
                            hlsUrl: validHls ?? extracted.hlsUrl ?? bestHlsFallback?.url,
                            audioUrl: validAdaptA ?? extracted.audioUrl,
                            muxedVideoUrl: validMux,
                            adaptiveVideoUrl: validAdaptV,
                            userAgent: extracted.userAgent,
                            sourceClient: extracted.sourceClient
                        )
                    }
                } else {
                    var validAudio: URL? = nil
                    if let aUrl = extracted.audioUrl,
                       await isDownloadableURL(aUrl, userAgent: extracted.userAgent) {
                        validAudio = aUrl
                    }
                    var validHls: URL? = nil
                    if validAudio == nil,
                       let hls = extracted.hlsUrl,
                       await isDownloadableURL(hls, userAgent: extracted.userAgent) {
                        validHls = hls
                    }
                    if validAudio != nil || validHls != nil {
                        return ExtractedStream(
                            videoId: extracted.videoId,
                            title: extracted.title,
                            channel: extracted.channel,
                            durationSeconds: extracted.durationSeconds,
                            isLive: extracted.isLive,
                            hlsUrl: validHls ?? bestHlsFallback?.url,
                            audioUrl: validAudio,
                            muxedVideoUrl: nil,
                            adaptiveVideoUrl: nil,
                            userAgent: extracted.userAgent,
                            sourceClient: extracted.sourceClient
                        )
                    }
                }
            }
        }
        // If all direct M4A/MP4 URLs returned 403, prefer an HLS stream (if any client returned one)
        if let hlsPick = bestHlsFallback {
            return ExtractedStream(
                videoId: hlsPick.stream.videoId,
                title: hlsPick.stream.title,
                channel: hlsPick.stream.channel,
                durationSeconds: hlsPick.stream.durationSeconds,
                isLive: hlsPick.stream.isLive,
                hlsUrl: hlsPick.url,
                audioUrl: nil,
                muxedVideoUrl: nil,
                adaptiveVideoUrl: nil,
                userAgent: hlsPick.stream.userAgent,
                sourceClient: hlsPick.stream.sourceClient
            )
        }
        return unverifiedFallback
    }

    /// Probes a full-file plain GET via URLSession.bytes (reads response headers ONLY, zero body RAM!)
    /// so YouTube IOS URLs that allow bytes=0-1023 but 403 full downloads are accurately rejected.
    private static func isDownloadableURL(_ url: URL, userAgent: String) async -> Bool {
        var getReq = URLRequest(url: url)
        getReq.httpMethod = "GET"
        getReq.timeoutInterval = 7
        getReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        getReq.setValue("*/*", forHTTPHeaderField: "Accept")
        getReq.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let (_, resp) = try? await URLSession.shared.bytes(for: getReq),
           let http = resp as? HTTPURLResponse {
            return (200...299).contains(http.statusCode)
        }
        return false
    }

    private static func requestPlayerStream(
        videoId: String,
        spec: InnertubeClientSpec,
        authHeaders: [String: String]? = nil
    ) async -> ExtractedStream? {
        var clientDict: [String: Any] = [
            "clientName": spec.name,
            "clientVersion": spec.version,
            "hl": "th",
            "gl": "TH"
        ]
        for (k, v) in spec.extraClientFields {
            clientDict[k] = v
        }

        var headers: [String: String] = [
            "X-YouTube-Client-Name": spec.clientId,
            "X-YouTube-Client-Version": spec.version
        ]
        if let authHeaders {
            for (k, v) in authHeaders {
                headers[k] = v
            }
        } else if let vd = await fetchVisitorData(for: spec) {
            clientDict["visitorData"] = vd
            headers["X-Goog-Visitor-Id"] = vd
        }

        let body: [String: Any] = [
            "videoId": videoId,
            "context": ["client": clientDict],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]

        guard let root = try? await postInnertube(
            url: playerURL,
            body: body,
            userAgent: spec.userAgent,
            extraHeaders: headers
        ) as? [String: Any],
              let playability = root["playabilityStatus"] as? [String: Any],
              (playability["status"] as? String) == "OK",
              let streamingData = root["streamingData"] as? [String: Any] else {
            return nil
        }

        let details = root["videoDetails"] as? [String: Any]
        let title = (details?["title"] as? String) ?? ""
        let author = (details?["author"] as? String) ?? ""
        let lengthSec = Double((details?["lengthSeconds"] as? String) ?? "0") ?? 0
        // Distinguish active live stream from archived past-livestream VOD (where isLiveContent stays true)
        let isLiveNow = (details?["isLive"] as? Bool) ?? false
        let isLiveContent = (details?["isLiveContent"] as? Bool) ?? false
        let isLive = isLiveNow || (isLiveContent && lengthSec <= 0)

        let hlsUrl: URL? = (streamingData["hlsManifestUrl"] as? String).flatMap(URL.init(string:))

        // Best direct audio/mp4 (AAC/M4A) stream, preferring default/original audio track over foreign dubs
        let adaptive = (streamingData["adaptiveFormats"] as? [[String: Any]]) ?? []
        let m4aCandidates = adaptive.compactMap { fmt -> (url: URL, isDefault: Bool, bitrate: Int)? in
            guard let urlStr = fmt["url"] as? String,
                  let url = URL(string: urlStr),
                  let mime = (fmt["mimeType"] as? String)?.lowercased(),
                  mime.hasPrefix("audio/mp4") else { return nil }
            let bitrate = (fmt["bitrate"] as? Int) ?? (fmt["averageBitrate"] as? Int) ?? 0
            let audioTrack = fmt["audioTrack"] as? [String: Any]
            let isDefault = (audioTrack == nil) || ((audioTrack?["audioIsDefault"] as? Bool) == true)
            return (url, isDefault, bitrate)
        }.sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.bitrate > rhs.bitrate
        }

        // Best adaptive H.264 video/mp4 stream (<= 720p) for lossless AVFoundation MP4 muxing
        let adaptiveVideoCandidates = adaptive.compactMap { fmt -> (url: URL, height: Int)? in
            guard let urlStr = fmt["url"] as? String,
                  let url = URL(string: urlStr),
                  let mime = (fmt["mimeType"] as? String)?.lowercased(),
                  mime.hasPrefix("video/mp4"),
                  mime.contains("avc1") else { return nil }
            let height = (fmt["height"] as? Int) ?? 0
            guard height > 0, height <= 720 else { return nil }
            return (url, height)
        }.sorted { $0.height > $1.height }

        // Best muxed MP4 fallback (video + audio)
        let formats = (streamingData["formats"] as? [[String: Any]]) ?? []
        let mp4Candidates = formats.compactMap { fmt -> (url: URL, height: Int)? in
            guard let urlStr = fmt["url"] as? String,
                  let url = URL(string: urlStr),
                  let mime = (fmt["mimeType"] as? String)?.lowercased(),
                  mime.hasPrefix("video/mp4") else { return nil }
            let height = (fmt["height"] as? Int) ?? 0
            return (url, height)
        }.sorted { $0.height > $1.height }

        let audioUrl = m4aCandidates.first?.url
        let muxedUrl = mp4Candidates.first?.url
        let adaptiveVideoUrl = adaptiveVideoCandidates.first?.url

        guard hlsUrl != nil || audioUrl != nil || muxedUrl != nil else {
            return nil
        }

        return ExtractedStream(
            videoId: videoId,
            title: title,
            channel: author,
            durationSeconds: lengthSec,
            isLive: isLive,
            hlsUrl: hlsUrl,
            audioUrl: audioUrl,
            muxedVideoUrl: muxedUrl,
            adaptiveVideoUrl: adaptiveVideoUrl,
            userAgent: spec.userAgent,
            sourceClient: spec.name
        )
    }

    // MARK: - HTTP Helper

    private static func postInnertube(
        url: URL,
        body: [String: Any],
        userAgent: String,
        extraHeaders: [String: String] = [:]
    ) async throws -> Any {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("th-TH,th;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw YouTubeNativeError.networkFailed
        }
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) else {
            throw YouTubeNativeError.parseFailed
        }
        return json
    }

    // MARK: - Recursive JSON Parsers (Search + Related)

    private static func collectVideos(
        from node: Any,
        into out: inout [YouTubeVideoItem],
        seen: inout Set<String>,
        hideShorts: Bool
    ) {
        if let dict = node as? [String: Any] {
            // Skip ad slots completely
            if dict["adSlotRenderer"] != nil ||
               dict["promotedSparklesWebRenderer"] != nil ||
               dict["promotedVideoRenderer"] != nil ||
               dict["inFeedAdLayoutRenderer"] != nil {
                return
            }

            if let vr = (dict["videoRenderer"] as? [String: Any]) ?? (dict["compactVideoRenderer"] as? [String: Any]),
               let item = parseClassicVideoRenderer(vr, hideShorts: hideShorts),
               !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
                return
            }

            if let pr = (dict["playlistRenderer"] as? [String: Any]) ?? (dict["radioRenderer"] as? [String: Any]),
               let item = parseClassicPlaylistRenderer(pr),
               !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
                return
            }

            if let lockup = dict["lockupViewModel"] as? [String: Any],
               let item = parseLockupViewModel(lockup, hideShorts: hideShorts),
               !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
                return
            }

            for key in dict.keys.sorted() {
                if let value = dict[key] {
                    collectVideos(from: value, into: &out, seen: &seen, hideShorts: hideShorts)
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectVideos(from: item, into: &out, seen: &seen, hideShorts: hideShorts)
            }
        }
    }

    private static func parseClassicVideoRenderer(_ v: [String: Any], hideShorts: Bool) -> YouTubeVideoItem? {
        guard let videoId = v["videoId"] as? String, isValidVideoId(videoId) else { return nil }
        guard let title = extractText(v["title"]), !title.isEmpty else { return nil }

        let channel = extractText(v["ownerText"]) ?? extractText(v["longBylineText"]) ?? extractText(v["shortBylineText"]) ?? ""
        let duration = extractText(v["lengthText"]) ?? ""
        let views = extractText(v["shortViewCountText"]) ?? extractText(v["viewCountText"]) ?? ""
        let isLive = duration.isEmpty && (
            views.contains("ดูอยู่") || views.lowercased().contains("watching") || hasLiveBadge(v)
        )

        if hideShorts && isShortDuration(duration) {
            return nil
        }

        let thumb = extractThumbnailUrl(v["thumbnail"]) ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        return YouTubeVideoItem(
            id: videoId,
            title: title,
            channel: channel,
            durationText: isLive ? "LIVE" : duration,
            viewCountText: views,
            isLive: isLive,
            thumbnailUrl: thumb
        )
    }

    private static func parseClassicPlaylistRenderer(_ p: [String: Any]) -> YouTubeVideoItem? {
        guard let playlistId = p["playlistId"] as? String, !playlistId.isEmpty else { return nil }
        guard let title = extractText(p["title"]), !title.isEmpty else { return nil }

        let channel = extractText(p["shortBylineText"]) ?? extractText(p["longBylineText"]) ?? "YouTube Playlist"
        let countStr = (p["videoCount"] as? String) ?? extractText(p["videoCountText"]) ?? ""
        let badge = countStr.isEmpty ? "Playlist" : "\(countStr) เพลง"

        var thumb = extractThumbnailUrl(p["thumbnail"])
        if thumb == nil, let thumbsArr = p["thumbnails"] as? [[String: Any]], let first = thumbsArr.first {
            thumb = extractThumbnailUrl(first)
        }

        return YouTubeVideoItem(
            id: "pl_\(playlistId)",
            title: title,
            channel: channel,
            durationText: badge,
            viewCountText: "เพลย์ลิสต์ YouTube",
            isLive: false,
            thumbnailUrl: thumb ?? "",
            playlistId: playlistId
        )
    }

    private static func parseLockupViewModel(_ lockup: [String: Any], hideShorts: Bool) -> YouTubeVideoItem? {
        guard let contentType = lockup["contentType"] as? String,
              let contentId = lockup["contentId"] as? String,
              !contentId.isEmpty else { return nil }

        let meta = (lockup["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        guard let title = (meta?["title"] as? [String: Any])?["content"] as? String, !title.isEmpty else {
            return nil
        }

        var channel = ""
        var views = ""
        if let rows = ((meta?["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any])?["metadataRows"] as? [[String: Any]] {
            if let firstParts = rows.first?["metadataParts"] as? [[String: Any]],
               let ch = (firstParts.first?["text"] as? [String: Any])?["content"] as? String {
                channel = ch
            }
            if rows.count > 1,
               let secondParts = rows[1]["metadataParts"] as? [[String: Any]],
               let vw = (secondParts.first?["text"] as? [String: Any])?["content"] as? String {
                views = vw
            }
        }

        var badgeText = ""
        var lockupThumb: String? = nil
        if let contentImg = lockup["contentImage"] as? [String: Any] {
            badgeText = findDurationBadge(in: contentImg) ?? ""
            lockupThumb = findLockupThumbnailUrl(in: contentImg)
        }

        // Playlist or YouTube Mix card
        if contentType == "LOCKUP_CONTENT_TYPE_PLAYLIST" || contentType == "LOCKUP_CONTENT_TYPE_MIX" {
            return YouTubeVideoItem(
                id: "pl_\(contentId)",
                title: title,
                channel: channel.isEmpty ? "YouTube Playlist" : channel,
                durationText: badgeText.isEmpty ? "Playlist" : badgeText,
                viewCountText: contentType == "LOCKUP_CONTENT_TYPE_MIX" ? "YouTube Mix" : "เพลย์ลิสต์ YouTube",
                isLive: false,
                thumbnailUrl: lockupThumb ?? "",
                playlistId: contentId
            )
        }

        guard contentType == "LOCKUP_CONTENT_TYPE_VIDEO", isValidVideoId(contentId) else { return nil }

        let isLive = badgeText.uppercased() == "LIVE" || badgeText == "สด"
        if hideShorts && isShortDuration(badgeText) {
            return nil
        }

        return YouTubeVideoItem(
            id: contentId,
            title: title,
            channel: channel,
            durationText: isLive ? "LIVE" : badgeText,
            viewCountText: views,
            isLive: isLive,
            thumbnailUrl: lockupThumb ?? "https://i.ytimg.com/vi/\(contentId)/hqdefault.jpg"
        )
    }

    private static func findLockupThumbnailUrl(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let sources = dict["sources"] as? [[String: Any]],
               let url = sources.last?["url"] as? String,
               url.hasPrefix("http") {
                return url
            }
            for key in dict.keys.sorted() {
                if let v = dict[key], let found = findLockupThumbnailUrl(in: v) { return found }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = findLockupThumbnailUrl(in: item) { return found }
            }
        }
        return nil
    }

    private static func findDurationBadge(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let badge = dict["thumbnailBadgeViewModel"] as? [String: Any],
               let txt = badge["text"] as? String, !txt.isEmpty {
                let style = (badge["badgeStyle"] as? String) ?? ""
                if style.contains("DEFAULT") || style.contains("LIVE") || txt.contains(":") || txt.uppercased() == "LIVE" || txt == "สด" || txt.contains("วิดีโอ") || txt.contains("video") {
                    return txt
                }
            }
            for key in dict.keys.sorted() {
                if let v = dict[key], let found = findDurationBadge(in: v) { return found }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = findDurationBadge(in: item) { return found }
            }
        }
        return nil
    }

    private static func hasLiveBadge(_ dict: [String: Any]) -> Bool {
        if let badges = dict["badges"] as? [[String: Any]] {
            for b in badges {
                if let style = (b["metadataBadgeRenderer"] as? [String: Any])?["style"] as? String,
                   style.contains("LIVE") {
                    return true
                }
            }
        }
        return false
    }

    private static func isShortDuration(_ text: String) -> Bool {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2 && parts[0] == 0 && parts[1] <= 60 { return true }
        if parts.count == 2 && parts[0] == 1 && parts[1] == 0 { return true }
        return false
    }

    private static func extractText(_ obj: Any?) -> String? {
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

    private static func extractThumbnailUrl(_ obj: Any?) -> String? {
        guard let dict = obj as? [String: Any],
              let thumbs = dict["thumbnails"] as? [[String: Any]],
              let best = thumbs.last?["url"] as? String else { return nil }
        if best.hasPrefix("//") { return "https:\(best)" }
        return best
    }
}
