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

    private static let desktopSafariUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
    private static let clientVersion = "2.20260101.00.00"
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
                // Strictly collect real .youtube.com session cookies (exclude accounts.youtube.com / google.com)
                let yt = cookies.filter { c in
                    let dom = c.domain.lowercased()
                    return (dom == ".youtube.com" || dom == "youtube.com" || dom.hasSuffix(".youtube.com")) &&
                        !dom.hasPrefix("accounts.")
                }
                continuation.resume(returning: yt)
            }
        }
    }

    private static func sha1Hex(_ input: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func buildCookieHeader() async -> String? {
        let cookies = await getYouTubeCookies()
        var ytMap: [String: String] = [:]
        for c in cookies where !c.value.isEmpty {
            ytMap[c.name] = c.value
        }
        let hasSapisid = (ytMap["SAPISID"] != nil) || (ytMap["__Secure-3PAPISID"] != nil) || (ytMap["__Secure-1PAPISID"] != nil)
        let hasSession = (ytMap["SID"] != nil) || (ytMap["__Secure-3PSID"] != nil) || (ytMap["__Secure-1PSID"] != nil) || (ytMap["LOGIN_INFO"] != nil)
        guard hasSapisid && hasSession else { return nil }
        return ytMap.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    func buildAuthHeaders(origin: String = "https://www.youtube.com") async -> [String: String]? {
        let cookies = await getYouTubeCookies()
        var ytMap: [String: String] = [:]
        for c in cookies where !c.value.isEmpty {
            ytMap[c.name] = c.value
        }

        let hasSession = (ytMap["SID"] != nil) || (ytMap["__Secure-3PSID"] != nil) || (ytMap["__Secure-1PSID"] != nil) || (ytMap["LOGIN_INFO"] != nil)
        guard hasSession else { return nil }

        let ts = Int(Date().timeIntervalSince1970)
        var authParts: [String] = []
        if let v = ytMap["SAPISID"], !v.isEmpty {
            authParts.append("SAPISIDHASH \(ts)_\(Self.sha1Hex("\(ts) \(v) \(origin)"))")
        }
        if let v = ytMap["__Secure-1PAPISID"], !v.isEmpty {
            authParts.append("SAPISID1PHASH \(ts)_\(Self.sha1Hex("\(ts) \(v) \(origin)"))")
        }
        if let v = ytMap["__Secure-3PAPISID"], !v.isEmpty {
            authParts.append("SAPISID3PHASH \(ts)_\(Self.sha1Hex("\(ts) \(v) \(origin)"))")
        }
        guard !authParts.isEmpty else { return nil }

        let cookieHeader = ytMap.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")

        return [
            "Cookie": cookieHeader,
            "Authorization": authParts.joined(separator: " "),
            "Origin": origin,
            "Referer": "\(origin)/",
            "X-Origin": origin,
            "X-Goog-AuthUser": "0",
            "X-YouTube-Client-Name": "1",
            "X-YouTube-Client-Version": Self.clientVersion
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
                    "clientVersion": Self.clientVersion,
                    "hl": "th",
                    "gl": "TH"
                ]
            ]
        ]
        var req = URLRequest(url: Self.accountMenuURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.httpShouldHandleCookies = false
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.desktopSafariUA, forHTTPHeaderField: "User-Agent")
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
