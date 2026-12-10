import CryptoKit
import Foundation
import SwiftUI
import WebKit

@MainActor
final class YouTubeAuthService: ObservableObject {
    static let shared = YouTubeAuthService()

    @Published var isSignedIn: Bool = false
    @Published var accountName: String = ""
    @Published var accountHandle: String = ""
    @Published var accountAvatarUrl: String = ""
    @Published var showLoginSheet: Bool = false

    private static let webUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
    private static let accountMenuURL =
        URL(string: "https://www.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false")!

    private init() {
        accountName = UserDefaults.standard.string(forKey: "kt3_accName") ?? ""
        accountHandle = UserDefaults.standard.string(forKey: "kt3_accHandle") ?? ""
        accountAvatarUrl = UserDefaults.standard.string(forKey: "kt3_accAvatar") ?? ""
    }

    // MARK: - Cookie Inspection & SAPISIDHASH

    func getYouTubeCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let yt = cookies.filter { c in
                    let dom = c.domain.lowercased()
                    return dom.contains("youtube.com") || dom.contains("google.com")
                }
                continuation.resume(returning: yt)
            }
        }
    }

    func buildAuthHeaders(origin: String = "https://www.youtube.com") async -> [String: String]? {
        let cookies = await getYouTubeCookies()
        // Deduplicate by cookie name, preferring youtube.com cookies
        var map: [String: String] = [:]
        for c in cookies where c.domain.lowercased().contains("google.com") {
            map[c.name] = c.value
        }
        for c in cookies where c.domain.lowercased().contains("youtube.com") {
            map[c.name] = c.value
        }

        guard let sapisid = map["SAPISID"] ?? map["__Secure-3PAPISID"], !sapisid.isEmpty else {
            return nil
        }
        let hasSession = (map["SID"] != nil) || (map["__Secure-3PSID"] != nil) || (map["LOGIN_INFO"] != nil)
        guard hasSession else { return nil }

        let ts = Int(Date().timeIntervalSince1970)
        let hashInput = "\(ts) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(hashInput.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        let authValue = "SAPISIDHASH \(ts)_\(hex)"

        // Send only youtube.com cookies in Cookie header to keep header clean
        var ytMap: [String: String] = [:]
        for c in cookies where c.domain.lowercased().contains("youtube.com") {
            ytMap[c.name] = c.value
        }
        if ytMap["SAPISID"] == nil, let v = map["SAPISID"] { ytMap["SAPISID"] = v }
        if ytMap["__Secure-3PAPISID"] == nil, let v = map["__Secure-3PAPISID"] { ytMap["__Secure-3PAPISID"] = v }
        let cookieHeader = ytMap.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")

        return [
            "Cookie": cookieHeader,
            "Authorization": authValue,
            "Origin": origin,
            "Referer": "\(origin)/",
            "X-Origin": origin,
            "X-Goog-AuthUser": "0"
        ]
    }

    func refreshAuthState() async {
        guard let headers = await buildAuthHeaders() else {
            isSignedIn = false
            return
        }
        isSignedIn = true
        await fetchAccountProfile(headers: headers)
    }

    func signOut() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let all: [HTTPCookie] = await withCheckedContinuation { cont in
            store.getAllCookies { cont.resume(returning: $0) }
        }
        for c in all {
            let dom = c.domain.lowercased()
            if dom.contains("youtube.com") || dom.contains("google.com") || dom.contains("googleapis.com") {
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    store.delete(c) { cont.resume() }
                }
            }
        }
        isSignedIn = false
        accountName = ""
        accountHandle = ""
        accountAvatarUrl = ""
        UserDefaults.standard.removeObject(forKey: "kt3_accName")
        UserDefaults.standard.removeObject(forKey: "kt3_accHandle")
        UserDefaults.standard.removeObject(forKey: "kt3_accAvatar")
    }

    // MARK: - Fetch Real Account Name / Avatar via Innertube

    private func fetchAccountProfile(headers: [String: String]) async {
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "th",
                    "gl": "TH"
                ]
            ]
        ]
        var req = URLRequest(url: Self.accountMenuURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.webUA, forHTTPHeaderField: "User-Agent")
        req.setValue("th-TH,th;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return }
        req.httpBody = bodyData

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) else {
            return
        }

        if let info = Self.extractAccountHeader(from: root) {
            accountName = info.name
            accountHandle = info.handle
            accountAvatarUrl = info.avatar
            UserDefaults.standard.set(info.name, forKey: "kt3_accName")
            UserDefaults.standard.set(info.handle, forKey: "kt3_accHandle")
            UserDefaults.standard.set(info.avatar, forKey: "kt3_accAvatar")
        }
    }

    private static func extractAccountHeader(from node: Any) -> (name: String, handle: String, avatar: String)? {
        if let dict = node as? [String: Any] {
            if let hdr = dict["activeAccountHeaderRenderer"] as? [String: Any] {
                let name = readText(hdr["accountName"]) ?? ""
                let handle = readText(hdr["channelHandle"]) ?? readText(hdr["email"]) ?? ""
                var avatar = ""
                if let photo = hdr["accountPhoto"] as? [String: Any],
                   let thumbs = photo["thumbnails"] as? [[String: Any]],
                   let raw = thumbs.last?["url"] as? String {
                    avatar = raw.hasPrefix("//") ? "https:\(raw)" : raw
                }
                if !name.isEmpty || !handle.isEmpty {
                    return (name.isEmpty ? "บัญชี YouTube" : name, handle, avatar)
                }
            }
            for k in dict.keys.sorted() {
                if let val = dict[k], let hit = extractAccountHeader(from: val) {
                    return hit
                }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let hit = extractAccountHeader(from: item) { return hit }
            }
        }
        return nil
    }

    private static func readText(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let s = dict["simpleText"] as? String, !s.isEmpty { return s }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }
}
