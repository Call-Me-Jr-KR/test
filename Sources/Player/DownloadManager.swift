import AVFoundation
import Foundation
import SwiftUI
import WebKit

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

private enum DownloadEngineError: LocalizedError {
    case httpStatus(Int)
    case emptyFile
    case noStreamAvailable
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code):
            return "เซิร์ฟเวอร์ปฏิเสธการดาวน์โหลด (HTTP \(code))"
        case .emptyFile:
            return "ไฟล์ที่โหลดมาว่างเปล่าหรือไม่ถูกต้อง"
        case .noStreamAvailable:
            return "ไม่พบลิงก์สตรีมที่ดาวน์โหลดได้สำหรับคลิปนี้"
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

    var onStatusToast: ((String) -> Void)? = nil

    private let downloadsDir: URL
    private let youtubeDir: URL
    private let browserDir: URL
    private let indexFileURL: URL

    private var activeSwiftTasks: [UUID: Task<Void, Never>] = [:]
    private var activeURLTasks: [UUID: URLSessionDownloadTask] = [:]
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
        activeDownloads.removeAll { $0.id == id }
    }

    // MARK: - YouTube Audio (M4A) Download

    func downloadYouTubeAudio(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?
    ) {
        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "M4A", source: .youtube, progress: 0.04, statusText: "กำลังค้นหาสตรีมเสียง..."),
            at: 0
        )

        let job = Task { [weak self] in
            guard let self else { return }
            defer { self.activeSwiftTasks.removeValue(forKey: dlId) }

            let stream = await YouTubeNativeService.extractVerifiedDownloadStream(
                videoId: video.id,
                wantVideo: false,
                otaClients: otaClients
            )
            guard !Task.isCancelled else { return }
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงลิงก์เสียง YouTube ของคลิปนี้ได้")
                return
            }

            let title = stream.title.isEmpty ? video.title : stream.title
            let safeBase = Self.sanitizeFileName(title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).m4a"
            let destURL = self.directory(for: .youtube).appendingPathComponent(finalName)

            if let audioUrl = stream.audioUrl {
                do {
                    let size = try await self.downloadFile(
                        id: dlId,
                        url: audioUrl,
                        destURL: destURL,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.08,
                        progressEnd: 0.98,
                        label: "M4A"
                    )
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        format: "M4A",
                        fileName: finalName,
                        size: size,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    // If audioUrl failed (e.g. 403), try HLS export fallback if available
                    if let hls = stream.hlsUrl {
                        self.startHLSExport(
                            id: dlId,
                            hlsUrl: hls,
                            title: title,
                            audioOnly: true,
                            source: .youtube,
                            sourceUrl: video.watchUrl,
                            thumbnailUrl: video.thumbnailUrl,
                            userAgent: stream.userAgent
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
                    audioOnly: true,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent
                )
            } else {
                self.finishWithError(id: dlId, message: "ไม่พบไฟล์เสียงสำหรับดาวน์โหลด")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - YouTube Video (MP4) Download (Direct Muxed OR Lossless H.264+AAC Mux)

    func downloadYouTubeVideo(
        video: YouTubeVideoItem,
        otaClients: [OTAInnertubeClient]?
    ) {
        let dlId = UUID()
        activeDownloads.insert(
            ActiveDownloadItem(id: dlId, title: video.title, format: "MP4", source: .youtube, progress: 0.04, statusText: "กำลังค้นหาสตรีม MP4..."),
            at: 0
        )

        let job = Task { [weak self] in
            guard let self else { return }
            defer { self.activeSwiftTasks.removeValue(forKey: dlId) }

            let stream = await YouTubeNativeService.extractVerifiedDownloadStream(
                videoId: video.id,
                wantVideo: true,
                otaClients: otaClients
            )
            guard !Task.isCancelled else { return }
            guard let stream else {
                self.finishWithError(id: dlId, message: "ไม่สามารถดึงสตรีมวิดีโอ YouTube ของคลิปนี้ได้")
                return
            }

            let title = stream.title.isEmpty ? video.title : stream.title
            let safeBase = Self.sanitizeFileName(title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).mp4"
            let destURL = self.directory(for: .youtube).appendingPathComponent(finalName)

            // Path 1: Direct muxed MP4 stream (fastest)
            if let mp4Url = stream.muxedVideoUrl {
                do {
                    let size = try await self.downloadFile(
                        id: dlId,
                        url: mp4Url,
                        destURL: destURL,
                        userAgent: stream.userAgent,
                        referer: nil,
                        cookieHeader: nil,
                        progressStart: 0.08,
                        progressEnd: 0.98,
                        label: "MP4"
                    )
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        format: "MP4",
                        fileName: finalName,
                        size: size,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    // Fall through to adaptive mux or HLS
                }
            }

            // Path 2: Download separate H.264 video + AAC audio and mux losslessly into MP4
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

                    self.updateActive(id: dlId, progress: 0.90, status: "กำลังรวมภาพ+เสียงเป็น MP4...")
                    let size = try await self.muxVideoAndAudio(videoURL: tmpVid, audioURL: tmpAud, destURL: destURL)
                    self.finishSuccess(
                        id: dlId,
                        title: title,
                        format: "MP4",
                        fileName: finalName,
                        size: size,
                        source: .youtube,
                        sourceUrl: video.watchUrl,
                        thumbnailUrl: video.thumbnailUrl
                    )
                    return
                } catch is CancellationError {
                    self.activeDownloads.removeAll { $0.id == dlId }
                    return
                } catch {
                    if let hls = stream.hlsUrl {
                        self.startHLSExport(
                            id: dlId,
                            hlsUrl: hls,
                            title: title,
                            audioOnly: false,
                            source: .youtube,
                            sourceUrl: video.watchUrl,
                            thumbnailUrl: video.thumbnailUrl,
                            userAgent: stream.userAgent
                        )
                        return
                    }
                    self.finishWithError(id: dlId, message: "โหลด MP4 ไม่สำเร็จ: \(error.localizedDescription)")
                    return
                }
            }

            // Path 3: HLS export fallback
            if let hls = stream.hlsUrl {
                self.startHLSExport(
                    id: dlId,
                    hlsUrl: hls,
                    title: title,
                    audioOnly: false,
                    source: .youtube,
                    sourceUrl: video.watchUrl,
                    thumbnailUrl: video.thumbnailUrl,
                    userAgent: stream.userAgent
                )
            } else {
                self.finishWithError(id: dlId, message: "คลิปนี้ไม่รองรับการดาวน์โหลด MP4 โดยตรง")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - Generic Web Page Media Download (With Real WKWebView Cookies + Referer)

    func downloadWebMedia(
        _ media: DetectedWebMedia,
        userAgent: String?
    ) {
        guard let url = URL(string: media.url) else {
            notifyStatus("ลิงก์สื่อไม่ถูกต้อง")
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

        if isHLS {
            startHLSExport(
                id: dlId,
                hlsUrl: url,
                title: media.title,
                audioOnly: false,
                source: .browser,
                sourceUrl: media.pageUrl.isEmpty ? media.url : media.pageUrl,
                thumbnailUrl: nil,
                userAgent: userAgent
            )
            return
        }

        let job = Task { [weak self] in
            guard let self else { return }
            defer { self.activeSwiftTasks.removeValue(forKey: dlId) }

            let cookieHeader = await self.fetchWebViewCookieHeader(for: url)
            let safeBase = Self.sanitizeFileName(media.title)
            let finalName = "\(safeBase)_\(String(dlId.uuidString.prefix(5))).\(ext)"
            let destURL = self.directory(for: .browser).appendingPathComponent(finalName)

            do {
                let size = try await self.downloadFile(
                    id: dlId,
                    url: url,
                    destURL: destURL,
                    userAgent: userAgent,
                    referer: media.pageUrl.isEmpty ? nil : media.pageUrl,
                    cookieHeader: cookieHeader,
                    progressStart: 0.06,
                    progressEnd: 0.98,
                    label: label
                )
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
                self.activeDownloads.removeAll { $0.id == dlId }
            } catch {
                self.finishWithError(id: dlId, message: "โหลดจากเว็บไม่สำเร็จ: \(error.localizedDescription)")
            }
        }
        activeSwiftTasks[dlId] = job
    }

    // MARK: - Core Synchronous-Move URLSession Downloader (Fixes iOS Temp File Deletion Bug!)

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
        if let ua = userAgent, !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        if let ref = referer, !ref.isEmpty {
            req.setValue(ref, forHTTPHeaderField: "Referer")
            if let refUrl = URL(string: ref), let scheme = refUrl.scheme, let host = refUrl.host {
                req.setValue("\(scheme)://\(host)", forHTTPHeaderField: "Origin")
            }
        }
        if let cookie = cookieHeader, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        return try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: req) { [weak self] tempURL, response, error in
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

                Task { @MainActor in
                    self?.taskProgressObservers[id]?.invalidate()
                    self?.taskProgressObservers.removeValue(forKey: id)
                    self?.activeURLTasks.removeValue(forKey: id)
                }
                continuation.resume(with: moveResult)
            }

            let obs = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
                let raw = max(0.0, min(1.0, prog.fractionCompleted))
                let scaled = progressStart + raw * (progressEnd - progressStart)
                Task { @MainActor in
                    self?.updateActive(id: id, progress: scaled, status: "กำลังโหลด \(label) \(Int(scaled * 100))%")
                }
            }

            self.activeURLTasks[id] = task
            self.taskProgressObservers[id] = obs
            task.resume()
        }
    }

    // MARK: - Lossless H.264 + AAC MP4 Muxer (Pure Apple AVFoundation)

    private func muxVideoAndAudio(videoURL: URL, audioURL: URL, destURL: URL) async throws -> Int64 {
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
        let range = CMTimeRange(start: .zero, duration: finalDur)

        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw DownloadEngineError.exportFailed("ไม่สามารถสร้างไฟล์ MP4 ได้")
        }

        try compVideo.insertTimeRange(range, of: srcVideo, at: .zero)
        try compAudio.insertTimeRange(range, of: srcAudio, at: .zero)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw DownloadEngineError.exportFailed("ไม่สามารถเปิด AVAssetExportSession ได้")
        }

        try? FileManager.default.removeItem(at: destURL)
        exporter.outputURL = destURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true

        return try await withCheckedThrowingContinuation { continuation in
            exporter.exportAsynchronously {
                if exporter.status == .completed {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                    let size = (attrs?[.size] as? Int64) ?? 0
                    continuation.resume(returning: size)
                } else {
                    let msg = exporter.error?.localizedDescription ?? "รวมไฟล์ MP4 ไม่สำเร็จ"
                    continuation.resume(throwing: DownloadEngineError.exportFailed(msg))
                }
            }
        }
    }

    // MARK: - HLS (.m3u8) -> MP4 / M4A Native Export

    private func startHLSExport(
        id: UUID,
        hlsUrl: URL,
        title: String,
        audioOnly: Bool,
        source: DownloadSource,
        sourceUrl: String,
        thumbnailUrl: String?,
        userAgent: String?
    ) {
        let options: [String: Any] = (userAgent?.isEmpty == false)
            ? [AVURLAssetHTTPUserAgentKey: userAgent!]
            : [:]
        let asset = AVURLAsset(url: hlsUrl, options: options)
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        let fileExt = audioOnly ? "m4a" : "mp4"
        let formatLabel = audioOnly ? "M4A" : "MP4"
        let fileType: AVFileType = audioOnly ? .m4a : .mp4

        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            finishWithError(id: id, message: "ไม่สามารถบันทึกสตรีม HLS เป็น \(formatLabel) ได้")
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
                    self.finishSuccess(
                        id: id,
                        title: title,
                        format: formatLabel,
                        fileName: finalName,
                        size: size,
                        source: source,
                        sourceUrl: sourceUrl,
                        thumbnailUrl: thumbnailUrl
                    )
                } else if session.status == .cancelled {
                    self.activeDownloads.removeAll { $0.id == id }
                } else {
                    let msg = session.error?.localizedDescription ?? "สตรีม HLS นี้ไม่รองรับการบันทึกตรง"
                    self.finishWithError(id: id, message: "บันทึก \(formatLabel) ไม่สำเร็จ: \(msg)")
                }
            }
        }
    }

    // MARK: - Helpers

    private func fetchWebViewCookieHeader(for url: URL) async -> String? {
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { list in
                cont.resume(returning: list)
            }
        }
        let host = (url.host ?? "").lowercased()
        let matching = cookies.filter { c in
            let dom = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return !dom.isEmpty && (host == dom || host.hasSuffix(".\(dom)"))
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
            source: source
        )
        downloadedItems.insert(item, at: 0)
        saveIndex()
        activeDownloads.removeAll { $0.id == id }
        notifyStatus("ดาวน์โหลด \"\(title.prefix(24))\" (\(format)) สำเร็จ!")
    }

    private func finishWithError(id: UUID, message: String) {
        activeDownloads.removeAll { $0.id == id }
        notifyStatus(message)
    }

    private func notifyStatus(_ msg: String) {
        lastStatusMessage = msg
        onStatusToast?(msg)
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?*\"<>|\n\r\t")
        let cleaned = raw.components(separatedBy: illegal).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "KONG_TUBE_Media" }
        return String(cleaned.prefix(48))
    }
}
