import SwiftUI

struct ContentView: View {
    @ObservedObject var browser: WebBrowserStore
    @ObservedObject var playlistStore: PlaylistStore
    @ObservedObject var settings: AppSettings

    @State private var showPlaylists = false
    @State private var showTools = false
    @State private var showVolumePopup = false
    @State private var showBlackout = false
    @FocusState private var isUrlFocused: Bool

    private let bgDark = Color(red: 13/255, green: 17/255, blue: 23/255)
    private let bgBar = Color(red: 20/255, green: 25/255, blue: 34/255)
    private let bgSubBar = Color(red: 16/255, green: 20/255, blue: 28/255)
    private let bgInput = Color(red: 11/255, green: 14/255, blue: 20/255)
    private let bgBtn = Color(red: 30/255, green: 36/255, blue: 48/255)
    private let border = Color(red: 38/255, green: 46/255, blue: 58/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let emeraldBorder = Color(red: 46/255, green: 130/255, blue: 74/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let amberBg = Color(red: 60/255, green: 44/255, blue: 16/255)
    private let amberFg = Color(red: 251/255, green: 191/255, blue: 36/255)
    private let redBg = Color(red: 64/255, green: 24/255, blue: 28/255)
    private let redFg = Color(red: 248/255, green: 113/255, blue: 113/255)

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            VStack(spacing: 0) {
                topNavBar
                presetAndEcoBar
                LiteWebViewRepresentable(webView: browser.webView)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomMediaBar
            }

            // Floating toast feedback
            if let toast = browser.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(emeraldFg)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(bgBar.opacity(0.95))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(emeraldBorder, lineWidth: 1))
                        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                        .padding(.bottom, 64)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if showVolumePopup {
                VerticalVolumeOverlay(browser: browser, settings: settings) {
                    showVolumePopup = false
                }
                .transition(.opacity)
            }

            if showBlackout {
                BlackoutOverlayView(browser: browser) {
                    showBlackout = false
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showPlaylists) {
            PlaylistSheetView(browser: browser, playlistStore: playlistStore, settings: settings)
        }
        .sheet(isPresented: $showTools) {
            ToolsSheetView(browser: browser, settings: settings) {
                showBlackout = true
            }
            .presentationDetents([.medium, .large])
        }
        .preferredColorScheme(.dark)
    }

    private var topNavBar: some View {
        HStack(spacing: 6) {
            Button {
                showPlaylists = true
            } label: {
                Image(systemName: "music.note.list")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 32)
                    .background(blueBg)
                    .foregroundColor(blueFg)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            Button { browser.goBack() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 32)
                    .background(bgBtn)
                    .foregroundColor(browser.canGoBack ? .white : .gray.opacity(0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .disabled(!browser.canGoBack)

            Button { browser.reload() } label: {
                Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 32)
                    .background(bgBtn)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            TextField("URL หรือค้นหาเพลง...", text: $browser.urlText)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .focused($isUrlFocused)
                .onSubmit {
                    browser.navigateSmart(browser.urlText)
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(bgInput)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))

            Button {
                browser.saveCurrentSong()
            } label: {
                Text("+ Save")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(emeraldBg)
                    .foregroundColor(emeraldFg)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(emeraldBorder, lineWidth: 1))
            }

            Button {
                showTools = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(browser.sleepTimerBadge != nil ? emeraldBg : bgBtn)
                    .foregroundColor(browser.sleepTimerBadge != nil ? emeraldFg : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(bgBar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 1)
        }
    }

    private var presetAndEcoBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                presetPill("YT Music", url: "https://music.youtube.com")
                presetPill("YouTube", url: "https://m.youtube.com")
                presetPill("SoundCloud", url: "https://soundcloud.com")
                presetPill("Radio", url: "litetune://radio")

                Rectangle().fill(border).frame(width: 1, height: 18).padding(.horizontal, 2)

                ecoPill(
                    title: settings.audioOnlyEco ? "● Audio" : "○ Audio",
                    active: settings.audioOnlyEco,
                    bg: emeraldBg, fg: emeraldFg, bdr: emeraldBorder
                ) { browser.toggleAudioOnly() }

                ecoPill(
                    title: settings.adBlockEnabled ? "● AdBlock" : "○ AdBlock",
                    active: settings.adBlockEnabled,
                    bg: emeraldBg, fg: emeraldFg, bdr: emeraldBorder
                ) { browser.toggleAdBlock() }

                ecoPill(
                    title: settings.blockImages ? "● No-Img" : "○ No-Img",
                    active: settings.blockImages,
                    bg: amberBg, fg: amberFg, bdr: Color(red: 146/255, green: 106/255, blue: 30/255)
                ) { browser.toggleBlockImages() }

                ecoPill(
                    title: settings.mixWithGames ? "● GameMix" : "○ LockCtrl",
                    active: settings.mixWithGames,
                    bg: blueBg, fg: blueFg, bdr: blueFg.opacity(0.6)
                ) { browser.toggleMixWithGames() }

                Rectangle().fill(border).frame(width: 1, height: 18).padding(.horizontal, 2)

                // Quick action pills
                ecoPill(title: "OLED", active: true, bg: Color.black, fg: emeraldFg, bdr: emeraldBorder) {
                    showBlackout = true
                }

                if let timerBadge = browser.sleepTimerBadge {
                    ecoPill(title: "⏱ \(timerBadge)", active: true, bg: emeraldBg, fg: emeraldFg, bdr: emeraldBorder) {
                        showTools = true
                    }
                }

                if abs(settings.playbackSpeed - 1.0) > 0.01 {
                    ecoPill(
                        title: String(format: "%.2fx", settings.playbackSpeed),
                        active: true, bg: blueBg, fg: blueFg, bdr: blueFg.opacity(0.6)
                    ) {
                        showTools = true
                    }
                }

                ecoPill(title: "PiP", active: false, bg: blueBg, fg: blueFg, bdr: border) {
                    browser.togglePiP()
                }

                ecoPill(title: "Clean", active: false, bg: amberBg, fg: amberFg, bdr: border) {
                    browser.cleanCache()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(bgSubBar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(border).frame(height: 1)
        }
    }

    private var bottomMediaBar: some View {
        HStack(spacing: 8) {
            Button { browser.handlePrevTrack() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 13))
                    .frame(width: 32, height: 32)
                    .background(bgBtn)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            Button { browser.sendMediaCommand("playpause") } label: {
                Image(systemName: browser.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14))
                    .frame(width: 36, height: 32)
                    .background(emeraldBg)
                    .foregroundColor(emeraldFg)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(emeraldBorder, lineWidth: 1))
            }

            Button { browser.handleNextTrack() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 13))
                    .frame(width: 32, height: 32)
                    .background(bgBtn)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            Text(browser.nowPlayingTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if !showVolumePopup {
                    let sysVol = AudioSessionManager.shared.currentSystemVolumePercent()
                    if sysVol > 0 { settings.musicVolume = sysVol }
                }
                withAnimation(.easeOut(duration: 0.14)) {
                    showVolumePopup.toggle()
                }
            } label: {
                Text(settings.isMuted ? "Muted ▴" : "Vol \(settings.musicVolume)% ▴")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(settings.isMuted ? redBg : bgBtn)
                    .foregroundColor(settings.isMuted ? redFg : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(bgBar)
        .overlay(alignment: .top) {
            Rectangle().fill(border).frame(height: 1)
        }
    }

    private func presetPill(_ label: String, url: String) -> some View {
        let isActive = browser.urlText.localizedCaseInsensitiveContains(url) ||
            (url.contains("youtube.com") && !url.contains("music.") && browser.currentUrl.contains("youtube.com") && !browser.currentUrl.contains("music.youtube.com"))
        return Button {
            browser.navigateSmart(url)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(isActive ? blueBg : bgBtn)
                .foregroundColor(isActive ? blueFg : .white)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(isActive ? blueFg.opacity(0.5) : border, lineWidth: 1))
        }
    }

    private func ecoPill(title: String, active: Bool, bg: Color, fg: Color, bdr: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(active ? bg : bgBtn)
                .foregroundColor(active ? fg : .gray)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? bdr : border, lineWidth: 1))
        }
    }
}
