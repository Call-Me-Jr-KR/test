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
    let clientId: String?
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
    private var cachedRules: OTAShieldRules? = nil
    private var cachedConfig: OTAConfig? = nil
    private var cachedPatchJS: String = ""

    init() {
        self.otaDir = AppStoragePaths.migratedDirectoryURL(dirName: "ota")

        let d = UserDefaults.standard
        self.installedVersion = d.string(forKey: "kong_ota_version") ?? "Built-in"
        self.lastNotes = d.string(forKey: "kong_ota_notes") ?? "ยังไม่ได้ซิงก์ OTA จาก GitHub"
        refreshCacheFromDisk()
    }

    var rulesFileURL: URL { otaDir.appendingPathComponent("shield-rules.json") }
    var patchJSFileURL: URL { otaDir.appendingPathComponent("kong-patch.js") }
    var configFileURL: URL { otaDir.appendingPathComponent("config.json") }
    var radioFileURL: URL { otaDir.appendingPathComponent("litetune-radio.html") }

    func otaRadioIfPresent() -> URL? {
        FileManager.default.fileExists(atPath: radioFileURL.path) ? radioFileURL : nil
    }

    func loadExtraRules() -> OTAShieldRules? {
        cachedRules
    }

    func loadConfig() -> OTAConfig? {
        cachedConfig
    }

    func loadPatchJS() -> String {
        cachedPatchJS
    }

    private func refreshCacheFromDisk() {
        if let data = try? Data(contentsOf: rulesFileURL) {
            cachedRules = try? JSONDecoder().decode(OTAShieldRules.self, from: data)
        } else {
            cachedRules = nil
        }
        if let data = try? Data(contentsOf: configFileURL) {
            cachedConfig = try? JSONDecoder().decode(OTAConfig.self, from: data)
        } else {
            cachedConfig = nil
        }
        cachedPatchJS = (try? String(contentsOf: patchJSFileURL, encoding: .utf8)) ?? ""
    }

    private func isSafeOTAPath(_ path: String) -> Bool {
        guard path.hasPrefix("ota/"),
              !path.contains(".."),
              !path.contains("://"),
              !path.contains("?"),
              !path.contains("#") else { return false }
        return true
    }

    /// Downloads, validates, and atomically applies the latest OTA rules, JS patch, and config from GitHub.
    func syncFromGitHub() async -> Bool {
        guard !isUpdating else { return false }
        isUpdating = true
        statusMessage = "กำลังเช็คอัปเดตสด (OTA) จาก GitHub..."
        defer { isUpdating = false }

        do {
            let manifestData = try await fetchFresh(path: "ota/manifest.json")
            let manifest = try JSONDecoder().decode(OTAManifest.self, from: manifestData)

            let rulesPath = manifest.files?.rules ?? "ota/shield-rules.json"
            let patchPath = manifest.files?.patchJs ?? "ota/kong-patch.js"
            let configPath = manifest.files?.config ?? "ota/config.json"

            guard isSafeOTAPath(rulesPath), isSafeOTAPath(patchPath), isSafeOTAPath(configPath) else {
                throw URLError(.badURL)
            }

            // Fetch & validate all 3 core OTA files BEFORE writing any of them to disk
            let rulesData = try await fetchFresh(path: rulesPath)
            let decodedRules = try JSONDecoder().decode(OTAShieldRules.self, from: rulesData)

            let configData = try await fetchFresh(path: configPath)
            let decodedConfig = try JSONDecoder().decode(OTAConfig.self, from: configData)

            let patchData = try await fetchFresh(path: patchPath)
            guard let patchStr = String(data: patchData, encoding: .utf8),
                  !patchStr.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else {
                throw URLError(.cannotDecodeContentData)
            }

            try rulesData.write(to: rulesFileURL, options: .atomic)
            try configData.write(to: configFileURL, options: .atomic)
            try patchData.write(to: patchJSFileURL, options: .atomic)

            cachedRules = decodedRules
            cachedConfig = decodedConfig
            cachedPatchJS = patchStr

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
        guard isSafeOTAPath(path) else { throw URLError(.badURL) }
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
