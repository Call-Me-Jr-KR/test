import Foundation
import UIKit

struct GitHubUpdateInfo {
    let latestVersion: String
    let currentVersion: String
    let isUpdateAvailable: Bool
    let releaseNotes: String
    let ipaDownloadUrl: String
    let releasePageUrl: String
}

@MainActor
final class AppUpdater: ObservableObject {
    static let githubRepo = "Call-Me-Jr-KR/test"
    static let sideStoreSourceUrl = "https://github.com/\(githubRepo)/releases/latest/download/apps.json"

    @Published var isChecking = false
    @Published var updateInfo: GitHubUpdateInfo? = nil
    @Published var errorMessage: String? = nil

    var currentVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return short
    }

    func checkForUpdates() async {
        isChecking = true
        errorMessage = nil
        defer { isChecking = false }

        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepo)/releases/latest") else {
            errorMessage = "URL ของ GitHub ไม่ถูกต้อง"
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("KONG_TUBE-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                errorMessage = "ไม่ได้รับการตอบกลับจาก GitHub"
                return
            }
            if http.statusCode == 404 {
                errorMessage = "ยังไม่มี Release บน GitHub (อัปเดต build-ios.yml เพื่อสร้าง Release อัตโนมัติ)"
                return
            }
            guard (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                errorMessage = "เช็คอัปเดตไม่สำเร็จ (HTTP \(http.statusCode))"
                return
            }

            let rawTag = (json["tag_name"] as? String) ?? "1.0.0"
            let cleanLatest = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let notes = (json["body"] as? String) ?? ""
            let pageUrl = (json["html_url"] as? String) ?? "https://github.com/\(Self.githubRepo)/releases/latest"

            var ipaUrl = "https://github.com/\(Self.githubRepo)/releases/latest/download/KONG_TUBE.ipa"
            if let assets = json["assets"] as? [[String: Any]],
               let ipaAsset = assets.first(where: { (($0["name"] as? String) ?? "").lowercased().hasSuffix(".ipa") }),
               let dl = ipaAsset["browser_download_url"] as? String {
                ipaUrl = dl
            }

            let newer = Self.isVersion(cleanLatest, newerThan: currentVersion)
            updateInfo = GitHubUpdateInfo(
                latestVersion: cleanLatest,
                currentVersion: currentVersion,
                isUpdateAvailable: newer,
                releaseNotes: notes,
                ipaDownloadUrl: ipaUrl,
                releasePageUrl: pageUrl
            )
        } catch {
            errorMessage = "เชื่อมต่อ GitHub ไม่ได้: \(error.localizedDescription)"
        }
    }

    func openInSideStore(ipaUrl: String) {
        let encoded = ipaUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ipaUrl
        if let url = URL(string: "sidestore://install?url=\(encoded)") {
            UIApplication.shared.open(url)
        }
    }

    func openInAltStore(ipaUrl: String) {
        let encoded = ipaUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ipaUrl
        if let url = URL(string: "altstore://install?url=\(encoded)") {
            UIApplication.shared.open(url)
        }
    }

    func openDirectDownload(ipaUrl: String) {
        if let url = URL(string: ipaUrl) {
            UIApplication.shared.open(url)
        }
    }

    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let lParts = local.split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}
