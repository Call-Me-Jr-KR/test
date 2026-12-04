import SwiftUI
import UIKit

struct WebBrowserTabView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var downloadManager: DownloadManager
    @ObservedObject var settings: AppSettings
    var isVisibleTab: Bool = true
    let onOpenDownloads: () -> Void
    let onOpenShield: () -> Void

    @State private var addressInput: String = ""
    @State private var showDetectedMediaSheet = false
    @State private var pendingOpenDownloads = false
    @State private var manualMediaUrl: String = ""
    @FocusState private var isAddressFocused: Bool

    private let bgDark = Color(red: 15/255, green: 15/255, blue: 15/255)
    private let bgBar = Color(red: 22/255, green: 22/255, blue: 26/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let border = Color(red: 46/255, green: 46/255, blue: 52/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    private let bookmarks: [(title: String, url: String)] = [
        ("Google", "https://www.google.com"),
        ("YouTube", "https://m.youtube.com"),
        ("SoundCloud", "https://soundcloud.com"),
        ("Dailymotion", "https://www.dailymotion.com"),
        ("Vimeo", "https://vimeo.com")
    ]

    private var currentYouTubeVideoId: String? {
        YouTubeNativeService.extractVideoId(from: browser.currentUrl)
    }

    private var totalDetectableCount: Int {
        browser.detectedWebMedia.count + (currentYouTubeVideoId != nil ? 1 : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            browserToolbar
            quickBookmarksBar

            ZStack(alignment: .bottomTrailing) {
                LiteWebViewRepresentable(
                    webView: browser.webView,
                    isActiveHost: isVisibleTab && !player.showFullPlayer
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Floating Media Sniffer Download Button
                Button {
                    showDetectedMediaSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                        if totalDetectableCount > 0 {
                            Text("โหลดวิดีโอ (\(totalDetectableCount))")
                                .font(.system(size: 12.5, weight: .bold))
                        } else {
                            Text("สแกนวิดีโอ")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(totalDetectableCount > 0 ? crimson : bgBar.opacity(0.95))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(totalDetectableCount > 0 ? Color.white.opacity(0.25) : border, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
                }
                .padding(.trailing, 14)
                .padding(.bottom, 14)
            }
        }
        .background(bgDark)
        .onAppear {
            if player.activeEngine != .webFallback {
                browser.setCleanPlayerMode(false)
            }
            if browser.currentUrl.isEmpty || browser.currentUrl == "about:blank" {
                addressInput = "https://www.google.com"
                browser.navigateWebBrowser("https://www.google.com")
            } else {
                addressInput = browser.currentUrl
            }
        }
        .onChange(of: isVisibleTab) { visible in
            if visible {
                if player.activeEngine != .webFallback {
                    browser.setCleanPlayerMode(false)
                }
                if !browser.currentUrl.isEmpty && browser.currentUrl != "about:blank" && !isAddressFocused {
                    addressInput = browser.currentUrl
                }
            } else {
                isAddressFocused = false
            }
        }
        .onChange(of: browser.currentUrl) { newUrl in
            if !isAddressFocused && newUrl != "about:blank" {
                addressInput = newUrl
            }
        }
        .sheet(isPresented: $showDetectedMediaSheet, onDismiss: {
            if pendingOpenDownloads {
                pendingOpenDownloads = false
                onOpenDownloads()
            }
        }) {
            detectedMediaSheet
        }
    }

    // MARK: - Top Browser Navigation & URL Bar

    private var browserToolbar: some View {
        HStack(spacing: 6) {
            Button { browser.goBack() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 32)
                    .background(bgChip)
                    .foregroundColor(browser.canGoBack ? .white : textMuted.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(!browser.canGoBack)

            Button { browser.goForward() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 32)
                    .background(bgChip)
                    .foregroundColor(browser.canGoForward ? .white : textMuted.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(!browser.canGoForward)

            HStack(spacing: 6) {
                TextField("พิมพ์ URL หรือค้นหา Google...", text: $addressInput)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .keyboardType(.webSearch)
                    .submitLabel(.go)
                    .focused($isAddressFocused)
                    .onSubmit {
                        isAddressFocused = false
                        browser.navigateWebBrowser(addressInput)
                    }

                if isAddressFocused && !addressInput.isEmpty {
                    Button {
                        addressInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(textMuted)
                    }
                    .accessibilityLabel("ล้างที่อยู่เว็บ")
                }

                Button {
                    if browser.isLoading {
                        browser.webView.stopLoading()
                    } else {
                        browser.reload()
                    }
                } label: {
                    Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(textMuted)
                }
                .accessibilityLabel(browser.isLoading ? "หยุดโหลด" : "โหลดหน้าใหม่")
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(bgDark)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))

            Button {
                onOpenShield()
            } label: {
                Image(systemName: settings.adBlockEnabled ? "shield.lefthalf.filled" : "shield.slash.fill")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 32)
                    .background(settings.adBlockEnabled ? emeraldBg : bgChip)
                    .foregroundColor(settings.adBlockEnabled ? emeraldFg : textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Button {
                onOpenDownloads()
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 30, height: 32)
                        .background(bgChip)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    if !downloadManager.activeDownloads.isEmpty {
                        Text("\(downloadManager.activeDownloads.count)")
                            .font(.system(size: 8.5, weight: .heavy))
                            .padding(.horizontal, 4)
                            .background(crimson)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .offset(x: 4, y: -4)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(bgBar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - Quick Bookmarks & Desktop/Mobile Toggle

    private var quickBookmarksBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(bookmarks, id: \.url) { bm in
                    Button {
                        isAddressFocused = false
                        addressInput = bm.url
                        browser.navigateWebBrowser(bm.url)
                    } label: {
                        Text(bm.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(bgChip)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }

                Button {
                    let next: String
                    switch settings.userAgentMode {
                    case "auto": next = "desktop"
                    case "desktop": next = "mobile"
                    default: next = "auto"
                    }
                    player.setUserAgentMode(next)
                } label: {
                    let label = settings.userAgentMode == "desktop" ? "Desktop" : (settings.userAgentMode == "mobile" ? "Mobile" : "Auto")
                    let icon = settings.userAgentMode == "desktop" ? "desktopcomputer" : (settings.userAgentMode == "mobile" ? "iphone" : "sparkles")
                    Label(label, systemImage: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(blueBg)
                        .foregroundColor(blueFg)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(bgDark)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 0.7)
        }
    }

    // MARK: - Detected Media Sheet

    private var detectedMediaSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Direct YouTube Video Extraction if browsing YouTube
                    if let ytId = currentYouTubeVideoId {
                        let rawTitle = browser.pageTitle.isEmpty ? (browser.webView.title ?? "YouTube Video") : browser.pageTitle
                        let ytTitle = PlaylistStore.cleanTitle(rawTitle, fallbackUrl: browser.currentUrl)
                        let ytItem = YouTubeVideoItem(id: ytId, title: ytTitle, channel: "YouTube")

                        VStack(alignment: .leading, spacing: 10) {
                            Text("ตรวจพบวิดีโอ YouTube ในหน้านี้")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(crimson)

                            Text(ytTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(2)

                            HStack(spacing: 8) {
                                Button {
                                    downloadManager.downloadYouTubeAudio(video: ytItem, otaClients: browser.otaManager.loadConfig()?.innertubeClients)
                                    showDetectedMediaSheet = false
                                    player.showToast("เริ่มดาวน์โหลดเสียง (M4A) แล้ว!")
                                } label: {
                                    Label("โหลดเสียง (M4A)", systemImage: "music.note")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(emeraldBg)
                                        .foregroundColor(emeraldFg)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }

                                Button {
                                    downloadManager.downloadYouTubeVideo(video: ytItem, otaClients: browser.otaManager.loadConfig()?.innertubeClients)
                                    showDetectedMediaSheet = false
                                    player.showToast("เริ่มดาวน์โหลดวิดีโอ (MP4) แล้ว!")
                                } label: {
                                    Label("โหลดวิดีโอ (MP4)", systemImage: "film.fill")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(crimson)
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                        .padding(12)
                        .background(bgBar)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(crimson.opacity(0.5), lineWidth: 1))
                    }

                    // Sniffed Web Page Videos & Audio
                    VStack(alignment: .leading, spacing: 8) {
                        Text("วิดีโอ / เสียงที่ตรวจพบจากหน้าเว็บ (\(browser.detectedWebMedia.count))")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(textMuted)

                        if browser.detectedWebMedia.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "waveform.and.magnifyingglass")
                                    .font(.system(size: 28))
                                    .foregroundColor(textMuted)
                                Text("ยังไม่พบลิงก์วิดีโอ — ลองกดเล่นวิดีโอบนหน้าเว็บก่อน 1-2 วินาที แล้วแตะปุ่มนี้อีกครั้ง")
                                    .font(.system(size: 12))
                                    .foregroundColor(textMuted)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(24)
                            .background(bgBar)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            ForEach(browser.detectedWebMedia) { media in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) {
                                        Text(media.ext)
                                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(media.ext == "MP3" || media.ext == "M4A" ? emeraldBg : crimsonBg)
                                            .foregroundColor(media.ext == "MP3" || media.ext == "M4A" ? emeraldFg : crimson)
                                            .clipShape(RoundedRectangle(cornerRadius: 5))

                                        Text(media.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Spacer()
                                    }

                                    Text(media.url)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(blueFg)
                                        .lineLimit(2)

                                    HStack(spacing: 8) {
                                        Button {
                                            downloadManager.downloadWebMedia(media, userAgent: browser.webView.customUserAgent)
                                            showDetectedMediaSheet = false
                                            player.showToast("เริ่มดาวน์โหลด \(media.ext) แล้ว!")
                                        } label: {
                                            Label("ดาวน์โหลดไฟล์นี้", systemImage: "arrow.down.circle.fill")
                                                .font(.system(size: 12, weight: .bold))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(crimson)
                                                .foregroundColor(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }

                                        Button {
                                            UIPasteboard.general.string = media.url
                                            player.showToast("คัดลอกลิงก์สื่อแล้ว")
                                        } label: {
                                            Image(systemName: "doc.on.doc")
                                                .font(.system(size: 12, weight: .semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(bgChip)
                                                .foregroundColor(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                    }
                                }
                                .padding(12)
                                .background(bgBar)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.8))
                            }
                        }
                    }

                    // Manual Direct Media URL Download
                    VStack(alignment: .leading, spacing: 8) {
                        Text("วางลิงก์ไฟล์วิดีโอ/เสียงโดยตรง (.mp4 / .mp3 / .m4a / .m3u8)")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(textMuted)

                        HStack(spacing: 8) {
                            TextField("https://example.com/video.mp4", text: $manualMediaUrl)
                                .font(.system(size: 12.5))
                                .foregroundColor(.white)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .onSubmit {
                                    startManualMediaDownload()
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 36)
                                .background(bgBar)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))

                            Button {
                                startManualMediaDownload()
                            } label: {
                                Text("โหลด")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .background(emeraldBg)
                                    .foregroundColor(emeraldFg)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("ดาวน์โหลดวิดีโอจากหน้าเว็บ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        pendingOpenDownloads = true
                        showDetectedMediaSheet = false
                    } label: {
                        Label("คลัง Browser (\(downloadManager.items(for: .browser).count))", systemImage: "folder.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(emeraldFg)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("ปิด") { showDetectedMediaSheet = false }
                        .foregroundColor(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func startManualMediaDownload() {
        let u = manualMediaUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: u),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            player.showToast("ลิงก์ไม่ถูกต้อง (ต้องขึ้นต้นด้วย http:// หรือ https://)")
            return
        }
        let lower = u.lowercased()
        let ext = lower.contains(".mp3") ? "MP3" : (lower.contains(".m4a") ? "M4A" : (lower.contains(".m3u8") ? "HLS" : "MP4"))
        let baseName = parsed.deletingPathExtension().lastPathComponent
        let cleanTitle = (baseName.isEmpty || baseName == "/") ? "Web Download" : baseName
        let item = DetectedWebMedia(
            id: u,
            url: u,
            title: cleanTitle,
            ext: ext,
            isHLS: ext == "HLS",
            pageUrl: browser.currentUrl
        )
        downloadManager.downloadWebMedia(item, userAgent: browser.webView.customUserAgent)
        manualMediaUrl = ""
        showDetectedMediaSheet = false
        player.showToast("เริ่มดาวน์โหลดแล้ว!")
    }
}
