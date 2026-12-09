import AVFoundation
import CoreMedia
import Foundation
import UIKit
import WebKit

enum DownloadSource: String, Codable, CaseIterable, Identifiable {
    case youtube = "youtube"
    case browser = "browser"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .youtube: return "YouTube"
        case .browser: return "Browser"
        }
    }

    var folderName: String {
        switch self {
        case .youtube: return "YouTube"
        case .browser: return "Browser"
        }
    }
}

struct DownloadedMediaItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let format: String // "M4A", "MP3", "MP4", "MOV"
    let fileName: String
    let fileSizeBytes: Int64
    let createdAt: Date
    let sourceUrl: String
    let thumbnailUrl: String?
    var source: DownloadSource? = .youtube
    var artist: String? = nil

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

private enum DownloadEngineError: LocalizedError {
    case httpStatus(Int)
    case emptyFile
    case noStreamAvailable
    case insufficientDiskSpace
    case invalidURL
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code):
            return "เซิร์ฟเวอร์ปฏิเสธการดาวน์โหลด (HTTP \(code))"
        case .emptyFile:
            return "ไฟล์ที่โหลดมาว่างเปล่าหรือไม่ถูกต้อง"
        case .noStreamAvailable:
            return "ไม่พบลิงก์สตรีมที่ดาวน์โหลดได้สำหรับคลิปนี้"
        case .insufficientDiskSpace:
            return "พื้นที่ว่างในเครื่องไม่เพียงพอสำหรับการดาวน์โหลด"
        case .invalidURL:
            return "ลิงก์สื่อไม่ถูกต้อง (รองรับเฉพาะ http/https)"
        case .exportFailed(let msg):
            return msg
        }
    }
}

@MainActor
final class DownloadManager: NSObject, ObservableObject {
    @Published var downloadedItems: [DownloadedMediaItem] = []
    @Published var activeDownloads: [ActiveDownloadItem] = []
    @Published var lastStatusMessage: String? = nil
    @Published var lastStatusIsError: Bool = false

    var onStatusToast: ((String) -> Void)? = nil

    private let downloadsDir: URL
    private let youtubeDir: URL
    private let browserDir: URL
    private let indexFileURL: URL
    private let ioQueue = DispatchQueue(label: "com.litetune.downloads.io", qos: .utility)
    private let cleanSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 300
        return URLSession(configuration: cfg)
    }()

    private var activeSwiftTasks: [UUID: Task<Void, Never>] = [:]
    private var activeURLTasks: [UUID: URLSessionDownloadTask] = [:]
    private var activeExports: [UUID: AVAssetExportSession] = [:]
    private var taskProgressObservers: [UUID: NSKeyValueObservation] = [:]
    private var exportTimers: [UUID: Timer] = [:]
    private var lastProgressEmit: [UUID: (progress: Double, time: TimeInterval)] = [:]

    override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.downloadsDir = docs.appendingPathComponent("Downloads", isDirectory: true)
        self.youtubeDir = downloadsDir.appendingPathComponent("YouTube", isDirectory: true)
        self.browserDir = downloadsDir.appendingPathComponent("Browser", isDirectory: true)
        self.indexFileURL = AppStoragePaths.migratedFileURL(fileName: "downloads_index.json")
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

    func clearStatusMessage() {
        lastStatusMessage = nil
        lastStatusIsError = false
    }

    /// Canonical, path-traversal-safe file URL inside `Downloads/`.
    func fileURL(for item: DownloadedMediaItem) -> URL {
        let safeName = (item.fileName as NSString).lastPathComponent
        let baseDir = directory(for: item.resolvedSource)
        let candidate = baseDir.appendingPathComponent(safeName).standardizedFileURL
        let rootPrefix = downloadsDir.standardizedFileURL.path + "/"
        if candidate.path.hasPrefix(rootPrefix) {
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            let legacy = downloadsDir.appendingPathComponent(safeName).standardizedFileURL
            if legacy.path.hasPrefix(rootPrefix), FileManager.default.fileExists(atPath: legacy.path) {
                return legacy
            }
            return candidate
        }
        return baseDir.appendingPathComponent("invalid")
    }

    /// Prunes entries deleted externally in the iOS Files app.
    func refreshFromDisk() {
        let before = downloadedItems.count
        let filtered = downloadedItems.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        if filtered.count != before {
            downloadedItems = filtered
            saveIndex()
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexFileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([DownloadedMediaItem].self, from: data) {
            downloadedItems = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        }
    }

    private func saveIndex() {
        let snapshot = downloadedItems
        let targetURL = indexFileURL
        ioQueue.async {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            enc.dateEncodingStrategy = .iso8601
            if let data = try? enc.encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    @discardableResult
    func deleteItem(_ item: DownloadedMediaItem) -> Bool {
        let target = fileURL(for: item)
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) {
            do {
                try fm.removeItem(at: target)
            } catch {
                notifyStatus("ลบไฟล์ไม่สำเร็จ: \(error.localizedDescription)", isError: true)
                return false
            }
        }
        downloadedItems.removeAll { $0.id == item.id }
        saveIndex()
        return true
    }

    func cancelDownload(id: UUID) {
        activeSwiftTasks[id]?.cancel()
        activeSwiftTasks.removeValue(forKey: id)
        activeURLTasks[id]?.cancel()
        activeURLTasks.removeValue(forKey: id)
        taskProgressObservers[id]?.invalidate()
        taskProgressObservers.removeValue(forKey: id)
        activeExports[id]?.cancelExport()
        activeExports.removeValue(forKey: id)
        exportTimers[id]?.invalidate()
        exportTimers.removeValue(forKey: id)
        lastProgressEmit.removeValue(forKey: id)
        activeDownloads.removeAll { $0.id == id }
    }

    private func hasSufficientDiskSpace(minimumBytes: Int64 = 50 * 1024 * 1024) -> Bool {
        if let values = try? downloadsDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let avail = values.volumeAvailableCapacityForImportantUsage {
            return avail >= minimumBytes
        }
        return true
    }

    // MARK: - YouTube Audio (M4A) Download (with Embedded Cover Art & Metadata + WebView Session Bypass)

    func downloadYouTubeAudio(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?,
        useWebSession: Bool = true
    ) {
        guard hasSufficientDiskSpace() else {
            notifyStatus(DownloadEngineError.insufficientDiskSpace.localizedDescription, isError: true)
            return
        }

        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "M4A", source: .youtube, progress: 0.04, statusText: "กำลังค้นหาสตรีมเสียง..."),
            at: 0
        )

        let job = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeSwiftTasks.removeValue(forKey: dlId)
                self.lastProgressEmit.removeValue(forKey: dlId)
            }

            let webAuth = useWebSession ? await YouTubeNativeService.fetchWebViewYouTubeAuthHeaders() : nil
            let stream = await YouTubeNativeService.extractVerifiedDownloadStream(
                videoId: video.id,
                wantVideo: false,
                otaClients: otaClients,
                webAuthHeaders: webAuth
            )
            guard !Task.isCancelled else { return }
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงลิงก์เสียง YouTube ของคลิปนี้ได้")
                return
            }

            let title = stream.title.isEmpty ? video.title : stream.title
            let artist = stream.channel.isEmpty ? (video.channel.isEmpty ? "YouTube" : video.channel) : stream.channel
            let safeBase = Self.sanitizeFileName(title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).m4a"
            let destURL = self.directory(for: .youtube).appendingPathComponent(finalName)

            if let audioUrl = stream.audioUrl {
                do {
                    let rawSize = try await self.downloadFile(
                        id: dlId,
                        url: audioUrl,
                        destURL: destURL,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.08,
                        progressEnd: 0.90,
                        label: "M4A"
                    )
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: destURL)
                        self.activeDownloads.removeAll { $0.id == dlId }
                        return
                    }
                    self.updateActive(id: dlId, progress: 0.94, status: "กำลังฝังปกเพลง & ชื่อศิลปิน...")
                    let finalSize = await self.embedMetadataAndArtwork(
                        fileURL: destURL,
                        fileType: .m4a,
                        title: title,
                        artist: artist,
                        thumbnailUrl: video.thumbnailUrl
                    ) ?? rawSize
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        artist: artist,
                        format: "M4A",
                        fileName: finalName,
                        size: finalSize,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    try? FileManager.default.removeItem(at: destURL)
                    guard !Task.isCancelled else { return }
                    if let hls = stream.hlsUrl {
                        self.startHLSExport(
                            id: dlId,
                            hlsUrl: hls,
                            title: title,
                            artist: artist,
                            audioOnly: true,
                            source: .youtube,
                            sourceUrl: video.watchUrl,
                            thumbnailUrl: video.thumbnailUrl,
                            userAgent: stream.userAgent,
                            referer: nil,
                            cookieHeader: nil
                        )
                        return
                    }
                    self.finishWithError(id: dlId, message: "โหลดเสียงไม่สำเร็จ: \(error.localizedDescription)")
                    return
                }
            } else if let hls = stream.hlsUrl {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: hls,
                    title: title,
                    artist: artist,
                    audioOnly: true,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil,
                    cookieHeader: nil
                )
            } else {
                self.finishWithError(id: dlId, message: "ไม่พบไฟล์เสียงสำหรับดาวน์โหลด")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - YouTube Video (MP4) Download (Direct Muxed OR Lossless H.264+AAC Mux + Metadata)

    func downloadYouTubeVideo(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?,
        useWebSession: Bool = true
    ) {
        guard hasSufficientDiskSpace(minimumBytes: 120 * 1024 * 1024) else {
            notifyStatus(DownloadEngineError.insufficientDiskSpace.localizedDescription, isError: true)
            return
        }

        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "MP4", source: .youtube, progress: 0.04, statusText: "กำลังค้นหาสตรีม MP4..."),
            at: 0
        )

        let job = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeSwiftTasks.removeValue(forKey: dlId)
                self.lastProgressEmit.removeValue(forKey: dlId)
            }

            let webAuth = useWebSession ? await YouTubeNativeService.fetchWebViewYouTubeAuthHeaders() : nil
            let stream = await YouTubeNativeService.extractVerifiedDownloadStream(
                videoId: video.id,
                wantVideo: true,
                otaClients: otaClients,
                webAuthHeaders: webAuth
            )
            guard !Task.isCancelled else { return }
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงสตรีมวิดีโอ YouTube ของคลิปนี้ได้")
                return
            }

            let title = stream.title.isEmpty ? video.title : stream.title
            let artist = stream.channel.isEmpty ? (video.channel.isEmpty ? "YouTube" : video.channel) : stream.channel
            let safeBase = Self.sanitizeFileName(title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).mp4"
            let destURL = self.directory(for: .youtube).appendingPathComponent(finalName)
            var lastErrorMessage: String? = nil

            // Path 1: Direct muxed MP4 stream (fastest)
            if let mp4Url = stream.muxedVideoUrl {
                do {
                    let rawSize = try await self.downloadFile(
                        id: dlId,
                        url: mp4Url,
                        destURL: destURL,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.08,
                        progressEnd: 0.92,
                        label: "MP4"
                    )
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: destURL)
                        self.activeDownloads.removeAll { $0.id == dlId }
                        return
                    }
                    let finalSize = await self.embedMetadataAndArtwork(
                        fileURL: destURL,
                        fileType: .mp4,
                        title: title,
                        artist: artist,
                        thumbnailUrl: video.thumbnailUrl
                    ) ?? rawSize
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        artist: artist,
                        format: "MP4",
                        fileName: finalName,
                        size: finalSize,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    try? FileManager.default.removeItem(at: destURL)
                    lastErrorMessage = error.localizedDescription
                }
            }

            guard !Task.isCancelled else { return }

            // Path 2: Download separate H.264 video + AAC audio and mux losslessly into MP4 (with artwork + metadata!)
            if let vUrl = stream.adaptiveVideoUrl, let aUrl = stream.audioUrl {
                let tmpDir = FileManager.default.temporaryDirectory
                let tmpVid = tmpDir.appendingPathComponent("kong_v_\(dlId.uuidString.prefix(6)).mp4")
                let tmpAud = tmpDir.appendingPathComponent("kong_a_\(dlId.uuidString.prefix(6)).m4a")
                defer {
                    try? FileManager.default.removeItem(at: tmpVid)
                    try? FileManager.default.removeItem(at: tmpAud)
                }

                do {
                    self.updateActive(id: dlId, progress: 0.08, status: "กำลังโหลดภาพ HD (1/2)...")
                    _ = try await self.downloadFile(
                        id: dlId,
                        url: vUrl,
                        destURL: tmpVid,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.08,
                        progressEnd: 0.65,
                        label: "ภาพ HD"
                    )
                    guard !Task.isCancelled else { return }

                    self.updateActive(id: dlId, progress: 0.66, status: "กำลังโหลดเสียง (2/2)...")
                    _ = try await self.downloadFile(
                        id: dlId,
                        url: aUrl,
                        destURL: tmpAud,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.66,
                        progressEnd: 0.88,
                        label: "เสียง"
                    )
                    guard !Task.isCancelled else { return }

                    self.updateActive(id: dlId, progress: 0.90, status: "กำลังรวมภาพ+เสียงและฝังปก...")
                    let metaItems = await Self.buildMetadataItems(title: title, artist: artist, thumbnailUrl: video.thumbnailUrl)
                    let size = try await self.muxVideoAndAudio(id: dlId, videoURL: tmpVid, audioURL: tmpAud, destURL: destURL, metadata: metaItems)
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: destURL)
                        self.activeDownloads.removeAll { $0.id == dlId }
                        return
                    }
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        artist: artist,
                        format: "MP4",
                        fileName: finalName,
                        size: size,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    try? FileManager.default.removeItem(at: destURL)
                    guard !Task.isCancelled else { return }
                    if let hls = stream.hlsUrl {
                        self.startHLSExport(
                            id: dlId,
                            hlsUrl: hls,
                            title: title,
                            artist: artist,
                            audioOnly: false,
                            source: .youtube,
                            sourceUrl: video.watchUrl,
                            thumbnailUrl: video.thumbnailUrl,
                            userAgent: stream.userAgent,
                            referer: nil,
                            cookieHeader: nil
                        )
                        return
                    }
                    self.finishWithError(id: dlId, message: "โหลด MP4 ไม่สำเร็จ: \(error.localizedDescription)")
                    return
                }
            }

            // Path 3: HLS export + Pure-Swift HLS Segment Downloader fallback
            if let hls = stream.hlsUrl {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: hls,
                    title: title,
                    artist: artist,
                    audioOnly: false,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent,
                    referer: nil,
                    cookieHeader: nil
                )
            } else if let errMsg = lastErrorMessage {
                self.finishWithError(id: dlId, message: "โหลด MP4 ไม่สำเร็จ: \(errMsg)")
            } else {
                self.finishWithError(id: dlId, message: "คลิปนี้ไม่รองรับการดาวน์โหลด MP4 โดยตรง")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - Generic Web Page Media Download (With Validated Scheme + Real WKWebView Cookies + Referer)

    func downloadWebMedia(
        _ media: DetectedWebMedia,
        userAgent: String?
    ) {
        guard let url = URL(string: media.url),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            notifyStatus(DownloadEngineError.invalidURL.localizedDescription, isError: true)
            return
        }

        guard hasSufficientDiskSpace() else {
            notifyStatus(DownloadEngineError.insufficientDiskSpace.localizedDescription, isError: true)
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
            ActiveDownloadItem(id: dlId, title: media.title, format: label, source: .browser, progress: 0.04, statusText: "กำลังเชื่อมต่อเว็บ..."),
            at: 0
        )

        let job = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeSwiftTasks.removeValue(forKey: dlId)
                self.lastProgressEmit.removeValue(forKey: dlId)
            }

            let cookieHeader = await self.fetchWebViewCookieHeader(for: url)
            guard !Task.isCancelled else {
                self.activeDownloads.removeAll { $0.id == dlId }
                return
            }

            let referer = media.pageUrl.isEmpty ? nil : media.pageUrl

            if isHLS {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: url,
                    title: media.title,
                    artist: url.host ?? "Web",
                    audioOnly: false,
                    source: .browser,
                    sourceUrl: media.pageUrl.isEmpty ? media.url : media.pageUrl,
                    thumbnailUrl: nil,
                    userAgent: userAgent,
                    referer: referer,
                    cookieHeader: cookieHeader
                )
                return
            }

            let safeBase = Self.sanitizeFileName(media.title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).\(ext)"
            let destURL = self.directory(for: .browser).appendingPathComponent(finalName)

            do {
                let size = try await self.downloadFileWith403Retry(
                    id: dlId,
                    url: url,
                    destURL: destURL,
                    userAgent: userAgent,
                    referer: referer,
                    cookieHeader: cookieHeader,
                    progressStart: 0.06,
                    progressEnd: 0.98,
                    label: label
                )
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                }
                self.finishSuccess(
                    id: dlId,
                    title: media.title,
                    format: label,
                    fileName: finalName,
                    size: size,
                    source: .browser,
                    sourceUrl: media.pageUrl.isEmpty ? media.url : media.pageUrl,
                    thumbnailUrl: nil
                )
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: destURL)
                self.activeDownloads.removeAll { $0.id == dlId }
            } catch {
                try? FileManager.default.removeItem(at: destURL)
                self.finishWithError(id: dlId, message: "โหลดจากเว็บไม่สำเร็จ: \(error.localizedDescription)")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - Core Synchronous-Move URLSession Downloader (with Clean Session & Web 403 Header Fallback)

    private func downloadFileWith403Retry(
        id: UUID,
        url: URL,
        destURL: URL,
        userAgent: String?,
        referer: String?,
        cookieHeader: String?,
        progressStart: Double,
        progressEnd: Double,
        label: String
    ) async throws -> Int64 {
        let attempts: [(ref: String?, cookie: String?)] = [
            (referer, cookieHeader),
            (referer, nil),
            (nil, nil)
        ]
        var lastErr: Error = DownloadEngineError.httpStatus(403)
        for (idx, attempt) in attempts.enumerated() {
            // Skip duplicate header combinations
            if idx > 0 {
                let prev = attempts[idx - 1]
                if prev.ref == attempt.ref && prev.cookie == attempt.cookie { continue }
            }
            do {
                return try await downloadFile(
                    id: id,
                    url: url,
                    destURL: destURL,
                    userAgent: userAgent,
                    referer: attempt.ref,
                    cookieHeader: attempt.cookie,
                    progressStart: progressStart,
                    progressEnd: progressEnd,
                    label: label
                )
            } catch let err as DownloadEngineError {
                lastErr = err
                if case .httpStatus(403) = err {
                    try? FileManager.default.removeItem(at: destURL)
                    continue
                }
                throw err
            }
        }
        throw lastErr
    }

    private func downloadFile(
        id: UUID,
        url: URL,
        destURL: URL,
        userAgent: String?,
        referer: String?,
        cookieHeader: String?,
        progressStart: Double,
        progressEnd: Double,
        label: String
    ) async throws -> Int64 {
        var req = URLRequest(url: url)
        req.timeoutInterval = 180
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let ua = userAgent, !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        if let ref = referer, !ref.isEmpty {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }
        if let cookie = cookieHeader, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        // Clean up observer & task reference deterministically when this call exits (no Step1/Step2 race!)
        var createdTask: URLSessionDownloadTask? = nil
        var createdObs: NSKeyValueObservation? = nil
        defer {
            createdObs?.invalidate()
            if let t = createdTask, self.activeURLTasks[id] === t {
                self.activeURLTasks.removeValue(forKey: id)
                self.taskProgressObservers.removeValue(forKey: id)
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = self.cleanSession.downloadTask(with: req) { tempURL, response, error in
                    // CRITICAL: Move tempURL SYNCHRONOUSLY inside this completion handler BEFORE returning,
                    // because iOS deletes tempURL immediately when this closure returns!
                    let moveResult: Result<Int64, Error>
                    if let error {
                        let ns = error as NSError
                        if ns.code == NSURLErrorCancelled {
                            moveResult = .failure(CancellationError())
                        } else {
                            moveResult = .failure(error)
                        }
                    } else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        moveResult = .failure(DownloadEngineError.httpStatus(http.statusCode))
                    } else if let tempURL {
                        do {
                            let fm = FileManager.default
                            let parent = destURL.deletingLastPathComponent()
                            if !fm.fileExists(atPath: parent.path) {
                                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                            }
                            if fm.fileExists(atPath: destURL.path) {
                                try fm.removeItem(at: destURL)
                            }
                            try fm.moveItem(at: tempURL, to: destURL)
                            let attrs = try fm.attributesOfItem(atPath: destURL.path)
                            let size = (attrs[.size] as? Int64) ?? 0
                            if size < 512 {
                                try? fm.removeItem(at: destURL)
                                moveResult = .failure(DownloadEngineError.emptyFile)
                            } else {
                                moveResult = .success(size)
                            }
                        } catch {
                            moveResult = .failure(error)
                        }
                    } else {
                        moveResult = .failure(DownloadEngineError.emptyFile)
                    }

                    continuation.resume(with: moveResult)
                }

                let obs = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
                    let raw = max(0.0, min(1.0, prog.fractionCompleted))
                    guard raw.isFinite else { return }
                    let scaled = progressStart + raw * (progressEnd - progressStart)
                    Task { @MainActor [weak self] in
                        self?.emitThrottledProgress(id: id, progress: scaled, label: label)
                    }
                }

                createdTask = task
                createdObs = obs
                self.activeURLTasks[id] = task
                self.taskProgressObservers[id] = obs
                task.resume()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.activeURLTasks[id]?.cancel()
            }
        }
    }

    private func emitThrottledProgress(id: UUID, progress: Double, label: String) {
        let now = Date().timeIntervalSinceReferenceDate
        if let prev = lastProgressEmit[id] {
            if abs(progress - prev.progress) < 0.01 && (now - prev.time) < 0.15 {
                return
            }
        }
        lastProgressEmit[id] = (progress, now)
        updateActive(id: id, progress: progress, status: "กำลังโหลด \(label) \(Int(progress * 100))%")
    }

    // MARK: - Lossless H.264 + AAC MP4 Muxer & Metadata Tagging (Pure Apple AVFoundation)

    private func muxVideoAndAudio(
        id: UUID,
        videoURL: URL,
        audioURL: URL,
        destURL: URL,
        metadata: [AVMetadataItem] = []
    ) async throws -> Int64 {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let vTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let aTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        guard let srcVideo = vTracks.first, let srcAudio = aTracks.first else {
            throw DownloadEngineError.exportFailed("ไม่พบแทร็กภาพหรือเสียงในไฟล์")
        }

        let vDur = try await videoAsset.load(.duration)
        let aDur = try await audioAsset.load(.duration)
        let finalDur = CMTimeMinimum(vDur, aDur)
        guard finalDur.isValid && !finalDur.isIndefinite && CMTimeGetSeconds(finalDur) > 0 else {
            throw DownloadEngineError.exportFailed("ความยาวไฟล์ไม่ถูกต้อง")
        }
        let range = CMTimeRange(start: .zero, duration: finalDur)

        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw DownloadEngineError.exportFailed("ไม่สามารถสร้างไฟล์ MP4 ได้")
        }

        try compVideo.insertTimeRange(range, of: srcVideo, at: .zero)
        // Preserve orientation for vertical/Shorts videos
        if let transform = try? await srcVideo.load(.preferredTransform) {
            compVideo.preferredTransform = transform
        }
        try compAudio.insertTimeRange(range, of: srcAudio, at: .zero)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw DownloadEngineError.exportFailed("ไม่สามารถเปิด AVAssetExportSession ได้")
        }

        try? FileManager.default.removeItem(at: destURL)
        exporter.outputURL = destURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        if !metadata.isEmpty {
            exporter.metadata = metadata
        }

        activeExports[id] = exporter
        defer {
            if activeExports[id] === exporter {
                activeExports.removeValue(forKey: id)
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                exporter.exportAsynchronously {
                    if exporter.status == .completed {
                        let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                        let size = (attrs?[.size] as? Int64) ?? 0
                        if size < 512 {
                            try? FileManager.default.removeItem(at: destURL)
                            continuation.resume(throwing: DownloadEngineError.emptyFile)
                        } else {
                            continuation.resume(returning: size)
                        }
                    } else if exporter.status == .cancelled {
                        try? FileManager.default.removeItem(at: destURL)
                        continuation.resume(throwing: CancellationError())
                    } else {
                        try? FileManager.default.removeItem(at: destURL)
                        let msg = exporter.error?.localizedDescription ?? "รวมไฟล์ MP4 ไม่สำเร็จ"
                        continuation.resume(throwing: DownloadEngineError.exportFailed(msg))
                    }
                }
            }
        } onCancel: {
            exporter.cancelExport()
        }
    }

    /// Builds Apple AVMetadataItems (Title, Artist, JPEG Cover Art) for embedding into M4A/MP4 files.
    static func buildMetadataItems(title: String, artist: String?, thumbnailUrl: String?) async -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []

        if !title.isEmpty {
            let t = AVMutableMetadataItem()
            t.keySpace = .common
            t.key = AVMetadataKey.commonKeyTitle as NSString
            t.value = title as NSString
            items.append(t)
        }
        if let artist, !artist.isEmpty {
            let a = AVMutableMetadataItem()
            a.keySpace = .common
            a.key = AVMetadataKey.commonKeyArtist as NSString
            a.value = artist as NSString
            items.append(a)
        }
        if let thumbStr = thumbnailUrl,
           let url = URL(string: thumbStr),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let jpegData: Data? = await Task.detached(priority: .utility) {
                guard let (data, resp) = try? await URLSession.shared.data(from: url),
                      let http = resp as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let img = UIImage(data: data) else { return nil }
                return img.jpegData(compressionQuality: 0.85)
            }.value
            if let jpegData {
                let art = AVMutableMetadataItem()
                art.keySpace = .common
                art.key = AVMetadataKey.commonKeyArtwork as NSString
                art.value = jpegData as NSData
                art.dataType = kCMMetadataBaseDataType_JPEG as String
                items.append(art)
            }
        }
        return items
    }

    /// Losslessly embeds title, artist, and cover art into an existing M4A/MP4 file via passthrough export.
    /// Returns the new file size if tagging succeeded, or nil (preserving original file untouched).
    private func embedMetadataAndArtwork(
        fileURL: URL,
        fileType: AVFileType,
        title: String,
        artist: String?,
        thumbnailUrl: String?
    ) async -> Int64? {
        let meta = await Self.buildMetadataItems(title: title, artist: artist, thumbnailUrl: thumbnailUrl)
        guard !meta.isEmpty else { return nil }

        let asset = AVURLAsset(url: fileURL)
        let exporter: AVAssetExportSession
        if let pass = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
           pass.supportedFileTypes.contains(fileType) {
            exporter = pass
        } else if fileType == .m4a,
                  let m4aExp = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A),
                  m4aExp.supportedFileTypes.contains(.m4a) {
            exporter = m4aExp
        } else {
            return nil
        }

        let ext = (fileType == .m4a) ? "m4a" : "mp4"
        let taggedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kong_tag_\(UUID().uuidString.prefix(8)).\(ext)")
        try? FileManager.default.removeItem(at: taggedURL)

        exporter.outputURL = taggedURL
        exporter.outputFileType = fileType
        exporter.shouldOptimizeForNetworkUse = true
        exporter.metadata = meta

        let ok: Bool = await withCheckedContinuation { cont in
            exporter.exportAsynchronously {
                cont.resume(returning: exporter.status == .completed)
            }
        }
        guard ok else {
            try? FileManager.default.removeItem(at: taggedURL)
            return nil
        }

        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: taggedURL.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        guard size >= 512 else {
            try? fm.removeItem(at: taggedURL)
            return nil
        }
        do {
            _ = try fm.replaceItemAt(fileURL, withItemAt: taggedURL)
            return size
        } catch {
            try? fm.removeItem(at: taggedURL)
            return nil
        }
    }

    /// Extracts embedded artwork from a downloaded offline M4A/MP4 file (works 100% offline in Airplane Mode!).
    static func extractEmbeddedArtwork(from fileURL: URL) async -> UIImage? {
        let asset = AVURLAsset(url: fileURL)
        guard let meta = try? await asset.load(.commonMetadata) else { return nil }
        for item in meta where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), let img = UIImage(data: data) {
                return img
            }
        }
        return nil
    }

    // MARK: - HLS (.m3u8) -> MP4 / M4A Native Export + Pure-Swift Segment Downloader Fallback

    private func startHLSExport(
        id: UUID,
        hlsUrl: URL,
        title: String,
        artist: String? = nil,
        audioOnly: Bool,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?,
        userAgent: String?,
        referer: String?,
        cookieHeader: String?
    ) {
        var options: [String: Any] = [:]
        if let ua = userAgent, !ua.isEmpty {
            options[AVURLAssetHTTPUserAgentKey] = ua
        }
        var headers: [String: String] = [:]
        if let ref = referer, !ref.isEmpty {
            headers["Referer"] = ref
        }
        if let cookie = cookieHeader, !cookie.isEmpty {
            headers["Cookie"] = cookie
        }
        if !headers.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }

        let asset = AVURLAsset(url: hlsUrl, options: options)
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        let fileExt = audioOnly ? "m4a" : "mp4"
        let formatLabel = audioOnly ? "M4A" : "MP4"
        let fileType: AVFileType = audioOnly ? .m4a : .mp4

        let safeBase = Self.sanitizeFileName(title)
        let finalName = "\(safeBase)_\(String(id.uuidString.prefix(5))).\(fileExt)"
        let destURL = directory(for: source).appendingPathComponent(finalName)

        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            // Fall back directly to Pure-Swift HLS Segment Downloader
            launchPureSwiftHLSDownload(
                id: id, hlsUrl: hlsUrl, destURL: destURL, finalName: finalName,
                title: title, artist: artist, audioOnly: audioOnly, formatLabel: formatLabel,
                fileType: fileType, source: source, sourceUrl: sourceUrl,
                thumbnailUrl: thumbnailUrl, userAgent: userAgent, referer: referer, cookieHeader: cookieHeader
            )
            return
        }

        try? FileManager.default.removeItem(at: destURL)
        session.outputURL = destURL
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        activeExports[id] = session
        updateActive(id: id, progress: 0.1, status: "กำลังบันทึกสตรีม \(formatLabel)...")

        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let exp = self.activeExports[id] else { return }
                let p = Double(exp.progress)
                self.updateActive(id: id, progress: max(0.1, min(0.95, p)), status: "กำลังบันทึก \(Int(p * 100))%")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        exportTimers[id] = timer

        session.exportAsynchronously { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.exportTimers[id]?.invalidate()
                self.exportTimers.removeValue(forKey: id)
                self.activeExports.removeValue(forKey: id)

                if session.status == .completed {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                    let rawSize = (attrs?[.size] as? Int64) ?? 0
                    if rawSize < 512 {
                        try? FileManager.default.removeItem(at: destURL)
                        self.launchPureSwiftHLSDownload(
                            id: id, hlsUrl: hlsUrl, destURL: destURL, finalName: finalName,
                            title: title, artist: artist, audioOnly: audioOnly, formatLabel: formatLabel,
                            fileType: fileType, source: source, sourceUrl: sourceUrl,
                            thumbnailUrl: thumbnailUrl, userAgent: userAgent, referer: referer, cookieHeader: cookieHeader
                        )
                    } else {
                        let finalSize = await self.embedMetadataAndArtwork(
                            fileURL: destURL,
                            fileType: fileType,
                            title: title,
                            artist: artist,
                            thumbnailUrl: thumbnailUrl
                        ) ?? rawSize
                        self.finishSuccess(
                            id: id,
                            title: title,
                            artist: artist,
                            format: formatLabel,
                            fileName: finalName,
                            size: finalSize,
                            source: source,
                            sourceUrl: sourceUrl,
                            thumbnailUrl: thumbnailUrl
                        )
                    }
                } else if session.status == .cancelled {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == id }
                } else {
                    try? FileManager.default.removeItem(at: destURL)
                    // Fallback to Pure-Swift HLS Segment Downloader!
                    self.launchPureSwiftHLSDownload(
                        id: id, hlsUrl: hlsUrl, destURL: destURL, finalName: finalName,
                        title: title, artist: artist, audioOnly: audioOnly, formatLabel: formatLabel,
                        fileType: fileType, source: source, sourceUrl: sourceUrl,
                        thumbnailUrl: thumbnailUrl, userAgent: userAgent, referer: referer, cookieHeader: cookieHeader
                    )
                }
            }
        }
    }

    private func launchPureSwiftHLSDownload(
        id: UUID,
        hlsUrl: URL,
        destURL: URL,
        finalName: String,
        title: String,
        artist: String?,
        audioOnly: Bool,
        formatLabel: String,
        fileType: AVFileType,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?,
        userAgent: String?,
        referer: String?,
        cookieHeader: String?
    ) {
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.activeSwiftTasks.removeValue(forKey: id) }
            do {
                let rawSize = try await self.downloadHLSViaSegments(
                    id: id,
                    masterURL: hlsUrl,
                    destURL: destURL,
                    audioOnly: audioOnly,
                    fileType: fileType,
                    userAgent: userAgent,
                    referer: referer,
                    cookieHeader: cookieHeader
                )
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: destURL)
                    self.activeDownloads.removeAll { $0.id == id }
                    return
                }
                let finalSize = await self.embedMetadataAndArtwork(
                    fileURL: destURL,
                    fileType: fileType,
                    title: title,
                    artist: artist,
                    thumbnailUrl: thumbnailUrl
                ) ?? rawSize
                self.finishSuccess(
                    id: id,
                    title: title,
                    artist: artist,
                    format: formatLabel,
                    fileName: finalName,
                    size: finalSize,
                    source: source,
                    sourceUrl: sourceUrl,
                    thumbnailUrl: thumbnailUrl
                )
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: destURL)
                self.activeDownloads.removeAll { $0.id == id }
            } catch {
                try? FileManager.default.removeItem(at: destURL)
                self.finishWithError(id: id, message: "โหลดสตรีม HLS ไม่สำเร็จ: \(error.localizedDescription)")
            }
        }
        activeSwiftTasks[id] = task
    }

    /// Pure-Swift M3U8 parser + streaming segment downloader (no FFmpeg bloat!).
    /// Resolves master playlist -> selects best audio/video variant -> streams segments to disk -> remuxes via AVFoundation.
    private func downloadHLSViaSegments(
        id: UUID,
        masterURL: URL,
        destURL: URL,
        audioOnly: Bool,
        fileType: AVFileType,
        userAgent: String?,
        referer: String?,
        cookieHeader: String?
    ) async throws -> Int64 {
        updateActive(id: id, progress: 0.08, status: "กำลังอ่านรายการสตรีม HLS...")

        func makeReq(_ url: URL) -> URLRequest {
            var r = URLRequest(url: url)
            r.timeoutInterval = 30
            r.setValue("*/*", forHTTPHeaderField: "Accept")
            if let ua = userAgent, !ua.isEmpty { r.setValue(ua, forHTTPHeaderField: "User-Agent") }
            if let ref = referer, !ref.isEmpty { r.setValue(ref, forHTTPHeaderField: "Referer") }
            if let ck = cookieHeader, !ck.isEmpty { r.setValue(ck, forHTTPHeaderField: "Cookie") }
            return r
        }

        let (firstData, firstResp) = try await cleanSession.data(for: makeReq(masterURL))
        if let http = firstResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadEngineError.httpStatus(http.statusCode)
        }
        guard var manifestText = String(data: firstData, encoding: .utf8) else {
            throw DownloadEngineError.noStreamAvailable
        }
        var activeManifestURL = masterURL

        // If this is a Master Playlist, pick the best audio or video variant URL
        if manifestText.contains("#EXT-X-STREAM-INF") || manifestText.contains("#EXT-X-MEDIA:") {
            if let variantURL = Self.selectHLSVariantURL(from: manifestText, baseURL: masterURL, audioOnly: audioOnly) {
                let (vData, vResp) = try await cleanSession.data(for: makeReq(variantURL))
                if let http = vResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw DownloadEngineError.httpStatus(http.statusCode)
                }
                if let vText = String(data: vData, encoding: .utf8) {
                    manifestText = vText
                    activeManifestURL = variantURL
                }
            }
        }

        if manifestText.contains("#EXT-X-KEY:") && !manifestText.contains("METHOD=NONE") {
            throw DownloadEngineError.exportFailed("สตรีม HLS นี้ถูกเข้ารหัส DRM ไม่สามารถดาวน์โหลดได้")
        }

        // Parse optional #EXT-X-MAP init segment (for fMP4/AAC HLS) and media segments
        var initSegmentURL: URL? = nil
        var segmentURLs: [URL] = []
        for rawLine in manifestText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXT-X-MAP:"), let uri = Self.extractQuotedAttr("URI", from: line),
               let resolved = URL(string: uri, relativeTo: activeManifestURL)?.absoluteURL {
                initSegmentURL = resolved
            } else if !line.hasPrefix("#"),
                      let resolved = URL(string: line, relativeTo: activeManifestURL)?.absoluteURL {
                segmentURLs.append(resolved)
            }
        }

        guard !segmentURLs.isEmpty else {
            throw DownloadEngineError.noStreamAvailable
        }

        // Determine raw container extension based on segment URLs
        let firstSegPath = segmentURLs[0].path.lowercased()
        let rawExt: String
        if initSegmentURL != nil || firstSegPath.hasSuffix(".m4s") || firstSegPath.hasSuffix(".mp4") {
            rawExt = "mp4"
        } else if firstSegPath.hasSuffix(".aac") {
            rawExt = "aac"
        } else {
            rawExt = "ts"
        }

        let tmpRaw = FileManager.default.temporaryDirectory
            .appendingPathComponent("kong_hls_\(id.uuidString.prefix(8)).\(rawExt)")
        try? FileManager.default.removeItem(at: tmpRaw)
        FileManager.default.createFile(atPath: tmpRaw.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: tmpRaw) }

        let handle = try FileHandle(forWritingTo: tmpRaw)
        defer { try? handle.close() }

        if let initURL = initSegmentURL {
            let (initData, initResp) = try await cleanSession.data(for: makeReq(initURL))
            if let http = initResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadEngineError.httpStatus(http.statusCode)
            }
            handle.write(initData)
        }

        let total = segmentURLs.count
        for (idx, segURL) in segmentURLs.enumerated() {
            try Task.checkCancellation()
            let (segData, segResp) = try await cleanSession.data(for: makeReq(segURL))
            if let http = segResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadEngineError.httpStatus(http.statusCode)
            }
            handle.write(segData)
            let p = 0.10 + (Double(idx + 1) / Double(total)) * 0.78
            if idx == 0 || idx == total - 1 || idx % max(1, total / 25) == 0 {
                updateActive(id: id, progress: p, status: "กำลังโหลด HLS (\(idx + 1)/\(total))")
            }
        }
        try? handle.close()

        updateActive(id: id, progress: 0.90, status: "กำลังจัดรูปแบบไฟล์ \(audioOnly ? "M4A" : "MP4")...")

        // Remux concatenated segments cleanly into final M4A/MP4 via AVAssetExportSession
        let rawAsset = AVURLAsset(url: tmpRaw)
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetPassthrough
        let fm = FileManager.default
        let parent = destURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try? fm.removeItem(at: destURL)

        if let exporter = AVAssetExportSession(asset: rawAsset, presetName: preset),
           exporter.supportedFileTypes.contains(fileType) {
            exporter.outputURL = destURL
            exporter.outputFileType = fileType
            exporter.shouldOptimizeForNetworkUse = true
            let ok: Bool = await withCheckedContinuation { cont in
                exporter.exportAsynchronously {
                    cont.resume(returning: exporter.status == .completed)
                }
            }
            if ok {
                let attrs = try? fm.attributesOfItem(atPath: destURL.path)
                let sz = (attrs?[.size] as? Int64) ?? 0
                if sz >= 512 { return sz }
            }
            try? fm.removeItem(at: destURL)
        }

        // Direct move fallback for fMP4/AAC streams when AVAssetExportSession passthrough isn't applicable
        if rawExt == "mp4" || rawExt == "aac" {
            try fm.copyItem(at: tmpRaw, to: destURL)
            let attrs = try fm.attributesOfItem(atPath: destURL.path)
            let sz = (attrs[.size] as? Int64) ?? 0
            guard sz >= 512 else { throw DownloadEngineError.emptyFile }
            return sz
        }

        throw DownloadEngineError.exportFailed("ไม่สามารถแปลงสตรีม HLS เป็น \(audioOnly ? "M4A" : "MP4") ได้")
    }

    private static func selectHLSVariantURL(from manifest: String, baseURL: URL, audioOnly: Bool) -> URL? {
        let lines = manifest.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        if audioOnly {
            for line in lines where line.hasPrefix("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO") {
                if let uri = extractQuotedAttr("URI", from: line),
                   let url = URL(string: uri, relativeTo: baseURL)?.absoluteURL {
                    return url
                }
            }
        }

        var variants: [(bandwidth: Int, height: Int, url: URL)] = []
        var pendingBW = 0
        var pendingHeight = 0
        for line in lines {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pendingBW = extractIntAttr("BANDWIDTH", from: line) ?? 0
                if let resRange = line.range(of: "RESOLUTION="),
                   let xPart = line[resRange.upperBound...].split(separator: ",").first {
                    let dims = xPart.split(separator: "x")
                    if dims.count == 2, let h = Int(dims[1]) {
                        pendingHeight = h
                    }
                }
            } else if !line.isEmpty && !line.hasPrefix("#") && pendingBW > 0 {
                if let u = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    variants.append((pendingBW, pendingHeight, u))
                }
                pendingBW = 0
                pendingHeight = 0
            }
        }

        guard !variants.isEmpty else { return nil }
        if audioOnly {
            return variants.sorted { $0.bandwidth < $1.bandwidth }.first?.url
        }
        // Prefer highest quality <= 720p for fast mobile downloads
        let capped = variants.filter { $0.height == 0 || $0.height <= 720 }
        let pool = capped.isEmpty ? variants : capped
        return pool.sorted { $0.bandwidth > $1.bandwidth }.first?.url
    }

    private static func extractQuotedAttr(_ name: String, from line: String) -> String? {
        let key = "\(name)=\""
        guard let start = line.range(of: key)?.upperBound,
              let end = line[start...].firstIndex(of: "\"") else { return nil }
        return String(line[start..<end])
    }

    private static func extractIntAttr(_ name: String, from line: String) -> Int? {
        let key = "\(name)="
        guard let start = line.range(of: key)?.upperBound else { return nil }
        let rest = line[start...]
        let digits = rest.prefix { $0.isNumber }
        return Int(digits)
    }

    // MARK: - Helpers

    private func fetchWebViewCookieHeader(for url: URL) async -> String? {
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { list in
                cont.resume(returning: list)
            }
        }
        let host = (url.host ?? "").lowercased()
        let isHTTPS = (url.scheme?.lowercased() == "https")
        let reqPath = url.path.isEmpty ? "/" : url.path
        let now = Date()

        let matching = cookies.filter { c in
            // 1. Expiration check
            if let exp = c.expiresDate, exp < now { return false }
            // 2. Secure flag check (never leak Secure cookies over plaintext HTTP)
            if c.isSecure && !isHTTPS { return false }
            // 3. Domain check (host-only vs leading-dot subdomain)
            let rawDom = c.domain.lowercased()
            let cleanDom = rawDom.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !cleanDom.isEmpty else { return false }
            let domainMatch = rawDom.hasPrefix(".")
                ? (host == cleanDom || host.hasSuffix(".\(cleanDom)"))
                : (host == cleanDom)
            guard domainMatch else { return false }
            // 4. Path check
            let cookiePath = c.path.isEmpty ? "/" : c.path
            if cookiePath == "/" { return true }
            return reqPath == cookiePath || reqPath.hasPrefix(cookiePath.hasSuffix("/") ? cookiePath : cookiePath + "/")
        }
        guard !matching.isEmpty else { return nil }
        return HTTPCookie.requestHeaderFields(with: matching)["Cookie"]
    }

    private func updateActive(id: UUID, progress: Double, status: String) {
        if let idx = activeDownloads.firstIndex(where: { $0.id == id }) {
            activeDownloads[idx].progress = progress
            activeDownloads[idx].statusText = status
        }
    }

    private func finishSuccess(
        id: UUID,
        title: String,
        artist: String? = nil,
        format: String,
        fileName: String,
        size: Int64,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?
    ) {
        let item = DownloadedMediaItem(
            id: id,
            title: title,
            format: format,
            fileName: fileName,
            fileSizeBytes: size,
            createdAt: Date(),
            sourceUrl: sourceUrl,
            thumbnailUrl: thumbnailUrl,
            source: source,
            artist: artist
        )
        downloadedItems.insert(item, at: 0)
        saveIndex()
        activeDownloads.removeAll { $0.id == id }
        notifyStatus("ดาวน์โหลด \"\(title.prefix(24))\" (\(format)) สำเร็จ!", isError: false)
    }

    private func finishWithError(id: UUID, message: String) {
        activeDownloads.removeAll { $0.id == id }
        notifyStatus(message, isError: true)
    }

    private func notifyStatus(_ msg: String, isError: Bool) {
        lastStatusMessage = msg
        lastStatusIsError = isError
        onStatusToast?(msg)
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        var illegal = CharacterSet(charactersIn: "/\\:?*\"<>|\n\r\t")
        illegal.formUnion(.controlCharacters)
        var cleaned = raw.components(separatedBy: illegal).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "KONG_TUBE_Media" }
        return String(cleaned.prefix(48))
    }
}
