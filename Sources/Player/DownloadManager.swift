import AVFoundation
import Foundation
import SwiftUI

enum DownloadSource: String, Codable, Equatable {
    case youtube
    case browser

    var folderName: String {
        switch self {
        case .youtube: return "YouTube"
        case .browser: return "Browser"
        }
    }

    var displayLabel: String {
        switch self {
        case .youtube: return "YouTube"
        case .browser: return "Browser"
        }
    }
}

struct DownloadedMediaItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let format: String // "M4A", "MP3", "MP4"
    let fileName: String
    let fileSizeBytes: Int64
    let createdAt: Date
    let sourceUrl: String
    let thumbnailUrl: String?
    var source: DownloadSource? = .youtube

    var resolvedSource: DownloadSource {
        if let source { return source }
        return sourceUrl.lowercased().contains("youtube.com") || sourceUrl.lowercased().contains("youtu.be")
            ? .youtube
            : .browser
    }

    var isVideo: Bool {
        format.uppercased() == "MP4" || format.uppercased() == "MOV"
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

struct ActiveDownloadItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let format: String
    let source: DownloadSource
    var progress: Double // 0.0 ... 1.0
    var statusText: String
}

struct DetectedWebMedia: Identifiable, Equatable {
    let id: String // normalized URL
    let url: String
    let title: String
    let ext: String // "MP4", "M4A", "MP3", "HLS", "WEBM"
    let isHLS: Bool
    let pageUrl: String
}

@MainActor
final class DownloadManager: NSObject, ObservableObject {
    @Published var downloadedItems: [DownloadedMediaItem] = []
    @Published var activeDownloads: [ActiveDownloadItem] = []
    @Published var lastStatusMessage: String? = nil

    private let downloadsDir: URL
    private let youtubeDir: URL
    private let browserDir: URL
    private let indexFileURL: URL
    private var activeTasks: [UUID: URLSessionDownloadTask] = [:]
    private var activeExports: [UUID: AVAssetExportSession] = [:]
    private var taskProgressObservers: [UUID: NSKeyValueObservation] = [:]
    private var exportTimers: [UUID: Timer] = [:]

    override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.downloadsDir = docs.appendingPathComponent("Downloads", isDirectory: true)
        self.youtubeDir = downloadsDir.appendingPathComponent("YouTube", isDirectory: true)
        self.browserDir = downloadsDir.appendingPathComponent("Browser", isDirectory: true)
        self.indexFileURL = docs.appendingPathComponent("downloads_index.json")
        super.init()
        try? FileManager.default.createDirectory(at: youtubeDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: browserDir, withIntermediateDirectories: true)
        loadIndex()
    }

    func items(for source: DownloadSource) -> [DownloadedMediaItem] {
        downloadedItems.filter { $0.resolvedSource == source }
    }

    func activeItems(for source: DownloadSource) -> [ActiveDownloadItem] {
        activeDownloads.filter { $0.source == source }
    }

    func directory(for source: DownloadSource) -> URL {
        source == .youtube ? youtubeDir : browserDir
    }

    func fileURL(for item: DownloadedMediaItem) -> URL {
        let sub = directory(for: item.resolvedSource).appendingPathComponent(item.fileName)
        if FileManager.default.fileExists(atPath: sub.path) {
            return sub
        }
        return downloadsDir.appendingPathComponent(item.fileName)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexFileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([DownloadedMediaItem].self, from: data) {
            // Filter out files that were deleted externally via iPhone Files app
            downloadedItems = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        }
    }

    private func saveIndex() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(downloadedItems) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }

    func deleteItem(_ item: DownloadedMediaItem) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
        downloadedItems.removeAll { $0.id == item.id }
        saveIndex()
    }

    func cancelDownload(id: UUID) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        taskProgressObservers[id]?.invalidate()
        taskProgressObservers.removeValue(forKey: id)
        activeExports[id]?.cancelExport()
        activeExports.removeValue(forKey: id)
        exportTimers[id]?.invalidate()
        exportTimers.removeValue(forKey: id)
        activeDownloads.removeAll { $0.id == id }
    }

    // MARK: - YouTube Audio (M4A) & Video (MP4) Downloads

    func downloadYouTubeAudio(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?
    ) {
        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "M4A", source: .youtube, progress: 0.05, statusText: "กำลังดึงลิงก์เสียง..."),
            at: 0
        )

        Task { [weak self] in
            guard let self else { return }
            let stream = await YouTubeNativeService.extractStream(videoId: video.id, otaClients: otaClients)
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงลิงก์เสียงของคลิปนี้ได้")
                return
            }

            if let audioUrl = stream.audioUrl {
                self.startDirectFileDownload(
                    id: dlId,
                    url: audioUrl,
                    title: stream.title.isEmpty ? video.title : stream.title,
                    fileExt: "m4a",
                    formatLabel: "M4A",
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil
                )
            } else if let hls = stream.hlsUrl {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: hls,
                    title: stream.title.isEmpty ? video.title : stream.title,
                    audioOnly: true,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil
                )
            } else {
                self.finishWithError(id: dlId, message: "ไม่พบไฟล์เสียงสำหรับดาวน์โหลด")
            }
        }
    }

    func downloadYouTubeVideo(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?
    ) {
        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "MP4", source: .youtube, progress: 0.05, statusText: "กำลังดึงลิงก์วิดีโอ MP4..."),
            at: 0
        )

        Task { [weak self] in
            guard let self else { return }
            let stream = await YouTubeNativeService.extractDirectMP4Stream(videoId: video.id, otaClients: otaClients)
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงลิงก์วิดีโอของคลิปนี้ได้")
                return
            }

            if let mp4Url = stream.muxedVideoUrl {
                self.startDirectFileDownload(
                    id: dlId,
                    url: mp4Url,
                    title: stream.title.isEmpty ? video.title : stream.title,
                    fileExt: "mp4",
                    formatLabel: "MP4",
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil
                )
            } else if let hls = stream.hlsUrl {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: hls,
                    title: stream.title.isEmpty ? video.title : stream.title,
                    audioOnly: false,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil
                )
            } else {
                self.finishWithError(id: dlId, message: "ไม่พบสตรีม MP4 สำหรับคลิปนี้")
            }
        }
    }

    // MARK: - Generic Web Page Media Download (MP4 / MP3 / M4A / HLS)

    func downloadWebMedia(
        _ media: DetectedWebMedia,
        userAgent: String?
    ) {
        guard let url = URL(string: media.url) else {
            lastStatusMessage = "ลิงก์สื่อไม่ถูกต้อง"
            return
        }

        let dlId = UUID()
        let isHLS = media.isHLS || media.url.lowercased().contains(".m3u8")
        let ext: String
        let label: String
        if isHLS {
            ext = "mp4"
            label = "MP4"
        } else {
            let lowerExt = media.ext.lowercased()
            if lowerExt == "mp3" { ext = "mp3"; label = "MP3" }
            else if lowerExt == "m4a" || lowerExt == "aac" { ext = "m4a"; label = "M4A" }
            else if lowerExt == "mov" { ext = "mov"; label = "MOV" }
            else { ext = "mp4"; label = "MP4" }
        }

        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: media.title, format: label, source: .browser, progress: 0.05, statusText: "กำลังเชื่อมต่อ..."),
            at: 0
        )

        if isHLS {
            startHLSExport(
                id: dlId,
                hlsUrl: url,
                title: media.title,
                audioOnly: false,
                source: .browser,
                sourceUrl: media.pageUrl.isEmpty ? media.url : media.pageUrl,
                thumbnailUrl: nil,
                userAgent: userAgent,
                referer: media.pageUrl
            )
        } else {
            startDirectFileDownload(
                id: dlId,
                url: url,
                title: media.title,
                fileExt: ext,
                formatLabel: label,
                source: .browser,
                sourceUrl: media.pageUrl.isEmpty ? media.url : media.pageUrl,
                thumbnailUrl: nil,
                userAgent: userAgent,
                referer: media.pageUrl
            )
        }
    }

    // MARK: - Direct HTTP Download Engine

    private func startDirectFileDownload(
        id: UUID,
        url: URL,
        title: String,
        fileExt: String,
        formatLabel: String,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?,
        userAgent: String?,
        referer: String?
    ) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        if let ua = userAgent, !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        if let ref = referer, !ref.isEmpty {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }

        updateActive(id: id, progress: 0.08, status: "กำลังดาวน์โหลด \(formatLabel)...")

        let task = URLSession.shared.downloadTask(with: req) { [weak self] tempURL, response, error in
            Task { @MainActor in
                guard let self else { return }
                self.taskProgressObservers[id]?.invalidate()
                self.taskProgressObservers.removeValue(forKey: id)
                self.activeTasks.removeValue(forKey: id)

                if let error {
                    let ns = error as NSError
                    if ns.code == NSURLErrorCancelled {
                        self.activeDownloads.removeAll { $0.id == id }
                        return
                    }
                    self.finishWithError(id: id, message: "ดาวน์โหลดไม่สำเร็จ: \(error.localizedDescription)")
                    return
                }

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    self.finishWithError(id: id, message: "เซิร์ฟเวอร์ปฏิเสธการดาวน์โหลด (HTTP \(http.statusCode))")
                    return
                }

                guard let tempURL else {
                    self.finishWithError(id: id, message: "ไม่พบไฟล์ที่ดาวน์โหลด")
                    return
                }

                let safeBase = Self.sanitizeFileName(title)
                let finalName = "\(safeBase)_\(String(id.uuidString.prefix(5))).\(fileExt)"
                let destURL = self.directory(for: source).appendingPathComponent(finalName)

                do {
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destURL)
                    let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                    let size = (attrs?[.size] as? Int64) ?? 0

                    let item = DownloadedMediaItem(
                        id: id,
                        title: title,
                        format: formatLabel,
                        fileName: finalName,
                        fileSizeBytes: size,
                        createdAt: Date(),
                        sourceUrl: sourceUrl,
                        thumbnailUrl: thumbnailUrl,
                        source: source
                    )
                    self.downloadedItems.insert(item, at: 0)
                    self.saveIndex()
                    self.activeDownloads.removeAll { $0.id == id }
                    self.lastStatusMessage = "ดาวน์โหลด \"\(title)\" (\(formatLabel)) เข้าโฟลเดอร์ \(source.folderName) สำเร็จ!"
                } catch {
                    self.finishWithError(id: id, message: "บันทึกไฟล์ไม่สำเร็จ: \(error.localizedDescription)")
                }
            }
        }

        let obs = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
            let pct = max(0.05, min(0.99, prog.fractionCompleted))
            Task { @MainActor in
                self?.updateActive(id: id, progress: pct, status: "กำลังโหลด \(Int(pct * 100))%")
            }
        }

        activeTasks[id] = task
        taskProgressObservers[id] = obs
        task.resume()
    }

    // MARK: - HLS (.m3u8) -> MP4 / M4A Native AVAssetExportSession

    private func startHLSExport(
        id: UUID,
        hlsUrl: URL,
        title: String,
        audioOnly: Bool,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?,
        userAgent: String?,
        referer: String?
    ) {
        var headers: [String: String] = [:]
        if let ua = userAgent, !ua.isEmpty { headers["User-Agent"] = ua }
        if let ref = referer, !ref.isEmpty { headers["Referer"] = ref }

        let options: [String: Any] = headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: hlsUrl, options: options)
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        let fileExt = audioOnly ? "m4a" : "mp4"
        let formatLabel = audioOnly ? "M4A" : "MP4"
        let fileType: AVFileType = audioOnly ? .m4a : .mp4

        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            finishWithError(id: id, message: "ไม่สามารถแปลงสตรีม HLS เป็น \(formatLabel) ได้")
            return
        }

        let safeBase = Self.sanitizeFileName(title)
        let finalName = "\(safeBase)_\(String(id.uuidString.prefix(5))).\(fileExt)"
        let destURL = directory(for: source).appendingPathComponent(finalName)
        try? FileManager.default.removeItem(at: destURL)

        session.outputURL = destURL
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        activeExports[id] = session
        updateActive(id: id, progress: 0.1, status: "กำลังบันทึกสตรีม \(formatLabel)...")

        let timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let exp = self.activeExports[id] else { return }
                let p = Double(exp.progress)
                self.updateActive(id: id, progress: max(0.1, min(0.99, p)), status: "กำลังบันทึก \(Int(p * 100))%")
            }
        }
        exportTimers[id] = timer

        session.exportAsynchronously { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.exportTimers[id]?.invalidate()
                self.exportTimers.removeValue(forKey: id)
                self.activeExports.removeValue(forKey: id)

                if session.status == .completed {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                    let size = (attrs?[.size] as? Int64) ?? 0
                    let item = DownloadedMediaItem(
                        id: id,
                        title: title,
                        format: formatLabel,
                        fileName: finalName,
                        fileSizeBytes: size,
                        createdAt: Date(),
                        sourceUrl: sourceUrl,
                        thumbnailUrl: thumbnailUrl,
                        source: source
                    )
                    self.downloadedItems.insert(item, at: 0)
                    self.saveIndex()
                    self.activeDownloads.removeAll { $0.id == id }
                    self.lastStatusMessage = "บันทึก \"\(title)\" (\(formatLabel)) เข้าโฟลเดอร์ \(source.folderName) สำเร็จ!"
                } else if session.status == .cancelled {
                    self.activeDownloads.removeAll { $0.id == id }
                } else {
                    let msg = session.error?.localizedDescription ?? "สตรีมนี้ไม่รองรับการบันทึกตรง"
                    self.finishWithError(id: id, message: "บันทึก \(formatLabel) ไม่สำเร็จ: \(msg)")
                }
            }
        }
    }

    private func updateActive(id: UUID, progress: Double, status: String) {
        if let idx = activeDownloads.firstIndex(where: { $0.id == id }) {
            activeDownloads[idx].progress = progress
            activeDownloads[idx].statusText = status
        }
    }

    private func finishWithError(id: UUID, message: String) {
        activeDownloads.removeAll { $0.id == id }
        lastStatusMessage = message
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?*\"<>|\n\r\t")
        let cleaned = raw.components(separatedBy: illegal).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "KONG_TUBE_Media" }
        return String(cleaned.prefix(48))
    }
}
