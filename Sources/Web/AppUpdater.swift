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
        guard !isChecking else { return }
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
               let dl = ipaAsset["browser_download_url"] as? String,
               Self.isTrustedHTTPSURL(dl) {
                ipaUrl = dl
            }

            let safePageUrl = Self.isTrustedHTTPSURL(pageUrl)
                ? pageUrl
                : "https://github.com/\(Self.githubRepo)/releases/latest"

            let newer = Self.isVersion(cleanLatest, newerThan: currentVersion)
            updateInfo = GitHubUpdateInfo(
                latestVersion: cleanLatest,
                currentVersion: currentVersion,
                isUpdateAvailable: newer,
                releaseNotes: notes,
                ipaDownloadUrl: ipaUrl,
                releasePageUrl: safePageUrl
            )
        } catch {
            errorMessage = "เชื่อมต่อ GitHub ไม่ได้: \(error.localizedDescription)"
        }
    }

    func openInSideStore(ipaUrl: String) {
        openWithStoreScheme("sidestore", appName: "SideStore", ipaUrl: ipaUrl)
    }

    func openInAltStore(ipaUrl: String) {
        openWithStoreScheme("altstore", appName: "AltStore", ipaUrl: ipaUrl)
    }

    private func openWithStoreScheme(_ scheme: String, appName: String, ipaUrl: String) {
        guard Self.isTrustedHTTPSURL(ipaUrl) else {
            errorMessage = "ลิงก์ดาวน์โหลดไม่ปลอดภัย"
            return
        }
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "install"
        comps.queryItems = [URLQueryItem(name: "url", value: ipaUrl)]
        guard let url = comps.url else { return }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url) { [weak self] success in
                if !success {
                    Task { @MainActor in
                        self?.errorMessage = "ไม่สามารถเปิด \(appName) ได้"
                    }
                }
            }
        } else {
            errorMessage = "ยังไม่ได้ติดตั้ง \(appName) บนเครื่องนี้ (ใช้ปุ่มโหลด .ipa ตรงแทนได้)"
        }
    }

    func openDirectDownload(ipaUrl: String) {
        guard Self.isTrustedHTTPSURL(ipaUrl), let url = URL(string: ipaUrl) else {
            errorMessage = "ลิงก์ดาวน์โหลดไม่ถูกต้อง"
            return
        }
        UIApplication.shared.open(url)
    }

    private static func isTrustedHTTPSURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".github.com") || host.hasSuffix(".githubusercontent.com")
    }

    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        func parse(_ v: String) -> (nums: [Int], isPreRelease: Bool) {
            let trimmed = v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let hasPre = trimmed.contains("-")
            let core = String(trimmed.split(separator: "-").first?.split(separator: "+").first ?? Substring(trimmed))
            let nums = core.split(separator: ".").compactMap { Int($0) }
            return (nums, hasPre)
        }
        let r = parse(remote)
        let l = parse(local)
        let count = max(r.nums.count, l.nums.count)
        for i in 0..<count {
            let rv = i < r.nums.count ? r.nums[i] : 0
            let lv = i < l.nums.count ? l.nums[i] : 0
            if rv != lv { return rv > lv }
        }
        // Stable release is newer than pre-release of the same numeric version
        if l.isPreRelease && !r.isPreRelease { return true }
        return false
    }
}
