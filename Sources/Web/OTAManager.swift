import Foundation

struct OTAManifest: Codable {
    let version: String
    let updatedAt: String?
    let notes: String?
    let files: OTAFiles?
}

struct OTAFiles: Codable {
    let rules: String?
    let patchJs: String?
    let config: String?
    let radioHtml: String?
}

struct OTAShieldRules: Codable {
    let extraAdHosts: [String]?
    let extraAdPaths: [String]?
    let extraTrackerHosts: [String]?
}

struct OTAInnertubeClient: Codable {
    let clientName: String
    let clientVersion: String
    let userAgent: String?
    let deviceMake: String?
    let deviceModel: String?
    let osName: String?
    let osVersion: String?
    let androidSdkVersion: Int?
}

struct OTAConfig: Codable {
    let desktopSafariUA: String?
    let mobileSafariUA: String?
    let extraHideSelectors: [String]?
    let innertubeClients: [OTAInnertubeClient]?
}

@MainActor
final class OTAManager: ObservableObject {
    static let repoRawBase = "https://raw.githubusercontent.com/Call-Me-Jr-KR/test/main/"

    @Published var installedVersion: String
    @Published var lastNotes: String
    @Published var isUpdating = false
    @Published var statusMessage: String? = nil

    private let otaDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.otaDir = docs.appendingPathComponent("ota", isDirectory: true)
        try? FileManager.default.createDirectory(at: otaDir, withIntermediateDirectories: true)

        let d = UserDefaults.standard
        self.installedVersion = d.string(forKey: "kong_ota_version") ?? "Built-in"
        self.lastNotes = d.string(forKey: "kong_ota_notes") ?? "ยังไม่ได้ซิงก์ OTA จาก GitHub"
    }

    var rulesFileURL: URL { otaDir.appendingPathComponent("shield-rules.json") }
    var patchJSFileURL: URL { otaDir.appendingPathComponent("kong-patch.js") }
    var configFileURL: URL { otaDir.appendingPathComponent("config.json") }
    var radioFileURL: URL { otaDir.appendingPathComponent("litetune-radio.html") }

    func otaRadioIfPresent() -> URL? {
        FileManager.default.fileExists(atPath: radioFileURL.path) ? radioFileURL : nil
    }

    func loadExtraRules() -> OTAShieldRules? {
        guard let data = try? Data(contentsOf: rulesFileURL) else { return nil }
        return try? JSONDecoder().decode(OTAShieldRules.self, from: data)
    }

    func loadConfig() -> OTAConfig? {
        guard let data = try? Data(contentsOf: configFileURL) else { return nil }
        return try? JSONDecoder().decode(OTAConfig.self, from: data)
    }

    func loadPatchJS() -> String {
        (try? String(contentsOf: patchJSFileURL, encoding: .utf8)) ?? ""
    }

    /// Downloads the latest OTA rules, JS patch, config, and Radio HTML directly from GitHub.
    /// Returns true if new or refreshed OTA files were applied.
    func syncFromGitHub() async -> Bool {
        isUpdating = true
        statusMessage = "กำลังเช็คอัปเดตสด (OTA) จาก GitHub..."
        defer { isUpdating = false }

        do {
            let manifestData = try await fetchFresh(path: "ota/manifest.json")
            let manifest = try JSONDecoder().decode(OTAManifest.self, from: manifestData)

            let rulesPath = manifest.files?.rules ?? "ota/shield-rules.json"
            let patchPath = manifest.files?.patchJs ?? "ota/kong-patch.js"
            let configPath = manifest.files?.config ?? "ota/config.json"
            let radioPath = manifest.files?.radioHtml ?? "ota/litetune-radio.html"

            if let data = try? await fetchFresh(path: rulesPath) {
                try? data.write(to: rulesFileURL, options: .atomic)
            }
            if let data = try? await fetchFresh(path: patchPath) {
                try? data.write(to: patchJSFileURL, options: .atomic)
            }
            if let data = try? await fetchFresh(path: configPath) {
                try? data.write(to: configFileURL, options: .atomic)
            }
            if let data = try? await fetchFresh(path: radioPath) {
                try? data.write(to: radioFileURL, options: .atomic)
            }

            installedVersion = manifest.version
            lastNotes = manifest.notes ?? "อัปเดต OTA v\(manifest.version) สำเร็จ"
            UserDefaults.standard.set(installedVersion, forKey: "kong_ota_version")
            UserDefaults.standard.set(lastNotes, forKey: "kong_ota_notes")
            statusMessage = "อัปเดตสดสำเร็จ! (OTA v\(manifest.version))"
            return true
        } catch {
            statusMessage = "อัปเดต OTA ไม่สำเร็จ: \(error.localizedDescription)"
            return false
        }
    }

    private func fetchFresh(path: String) async throws -> Data {
        let bust = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "\(Self.repoRawBase)\(path)?t=\(bust)") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
