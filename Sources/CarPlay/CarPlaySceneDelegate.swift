import CarPlay
import Combine
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private var controller: CarPlayController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        let ctrl = CarPlayController(interfaceController: interfaceController, observer: self)
        self.controller = ctrl
        ctrl.start()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.controller?.stop()
        self.controller = nil
    }

    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor in
            self.controller?.presentUpNextQueue()
        }
    }
}

@MainActor
private final class CarPlayController {
    private let interfaceController: CPInterfaceController
    private weak var nowPlayingObserver: CPNowPlayingTemplateObserver?
    private let container = AppContainer.shared
    private var cancellables: Set<AnyCancellable> = []

    private var recentTab: CPListTemplate?
    private var playlistsTab: CPListTemplate?
    private var offlineTab: CPListTemplate?
    private var radioTab: CPListTemplate?
    private var upNextTemplate: CPListTemplate?

    private var maxItemsPerList: Int {
        max(12, min(40, CPListTemplate.maximumItemCount))
    }

    init(interfaceController: CPInterfaceController, observer: CPNowPlayingTemplateObserver) {
        self.interfaceController = interfaceController
        self.nowPlayingObserver = observer
    }

    func start() {
        let recent = CPListTemplate(title: "ล่าสุด", sections: buildRecentSections())
        recent.tabTitle = "ล่าสุด"
        recent.tabImage = UIImage(systemName: "clock.fill")
        recent.emptyViewTitleVariants = ["ยังไม่มีประวัติการฟัง"]
        recent.emptyViewSubtitleVariants = ["ค้นหาและเล่นเพลงในแอป KONG_TUBE บน iPhone แล้วเพลงจะปรากฏที่นี่"]
        self.recentTab = recent

        let playlists = CPListTemplate(title: "เพลย์ลิสต์", sections: buildPlaylistsSections())
        playlists.tabTitle = "เพลย์ลิสต์"
        playlists.tabImage = UIImage(systemName: "music.note.list")
        playlists.emptyViewTitleVariants = ["ยังไม่มีเพลย์ลิสต์"]
        playlists.emptyViewSubtitleVariants = ["บันทึกเพลงเข้าเพลย์ลิสต์จากหน้าแอปบน iPhone"]
        self.playlistsTab = playlists

        let offline = CPListTemplate(title: "ออฟไลน์", sections: buildOfflineSections())
        offline.tabTitle = "ออฟไลน์"
        offline.tabImage = UIImage(systemName: "arrow.down.circle.fill")
        offline.emptyViewTitleVariants = ["ยังไม่มีไฟล์ออฟไลน์"]
        offline.emptyViewSubtitleVariants = ["ดาวน์โหลดเพลงเก็บไว้ฟังตอนขับรถได้จากหน้าแอปบน iPhone"]
        self.offlineTab = offline

        let radio = CPListTemplate(title: "วิทยุ 24 ชม.", sections: buildRadioSections())
        radio.tabTitle = "วิทยุ"
        radio.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")
        self.radioTab = radio

        let tabBar = CPTabBarTemplate(templates: [recent, playlists, offline, radio])
        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)

        configureNowPlayingTemplate()
        bindStores()
    }

    func stop() {
        if let observer = nowPlayingObserver {
            CPNowPlayingTemplate.shared.remove(observer)
        }
        cancellables.removeAll()
        recentTab = nil
        playlistsTab = nil
        offlineTab = nil
        radioTab = nil
        upNextTemplate = nil
    }

    // MARK: - Live Combine Subscriptions

    private func bindStores() {
        let player = container.player

        container.historyStore.$recentVideos
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshRecentTab()
            }
            .store(in: &cancellables)

        container.playlistStore.$playlists
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPlaylistsTab()
            }
            .store(in: &cancellables)

        container.downloadManager.$downloadedItems
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshOfflineTab()
            }
            .store(in: &cancellables)

        player.$localTracks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshOfflineTab()
            }
            .store(in: &cancellables)

        player.$upNextQueue
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshRecentTab()
                self?.refreshUpNextTemplate()
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)

        player.$currentTrackUrl
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshAllTabs()
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)

        player.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)

        container.settings.$shuffleEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)

        container.settings.$repeatPlaylist
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)

        container.settings.$playbackSpeed
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateNowPlayingButtons()
            }
            .store(in: &cancellables)
    }

    private func refreshAllTabs() {
        refreshRecentTab()
        refreshPlaylistsTab()
        refreshOfflineTab()
        refreshRadioTab()
        refreshUpNextTemplate()
    }

    private func refreshRecentTab() {
        recentTab?.updateSections(buildRecentSections())
    }

    private func refreshPlaylistsTab() {
        playlistsTab?.updateSections(buildPlaylistsSections())
    }

    private func refreshOfflineTab() {
        offlineTab?.updateSections(buildOfflineSections())
    }

    private func refreshRadioTab() {
        radioTab?.updateSections(buildRadioSections())
    }

    private func refreshUpNextTemplate() {
        upNextTemplate?.updateSections(buildUpNextSections())
    }

    // MARK: - Now Playing Template & Up Next

    private func configureNowPlayingTemplate() {
        let np = CPNowPlayingTemplate.shared
        np.isUpNextButtonEnabled = true
        np.upNextTitle = "คิวถัดไป"
        np.isAlbumArtistButtonEnabled = false
        if let observer = nowPlayingObserver {
            np.add(observer)
        }
        updateNowPlayingButtons()
    }

    private func updateNowPlayingButtons() {
        let player = container.player
        let settings = container.settings

        let shuffleBtn = CPNowPlayingShuffleButton { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.container.settings.shuffleEnabled.toggle()
                self.updateNowPlayingButtons()
            }
        }
        shuffleBtn.isSelected = settings.shuffleEnabled

        let repeatBtn = CPNowPlayingRepeatButton { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.container.settings.repeatPlaylist.toggle()
                self.updateNowPlayingButtons()
            }
        }
        repeatBtn.isSelected = settings.repeatPlaylist

        let rateBtn = CPNowPlayingPlaybackRateButton { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let steps: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
                let cur = self.container.settings.playbackSpeed
                if let idx = steps.firstIndex(where: { abs($0 - cur) < 0.05 }) {
                    self.container.player.setPlaybackSpeed(steps[(idx + 1) % steps.count])
                } else {
                    self.container.player.setPlaybackSpeed(1.0)
                }
                self.updateNowPlayingButtons()
            }
        }

        var buttons: [CPNowPlayingButton] = [shuffleBtn, repeatBtn, rateBtn]

        if player.sourceKind != .localFile,
           let heartImg = UIImage(systemName: player.isCurrentTrackSaved ? "heart.fill" : "heart") {
            let likeBtn = CPNowPlayingImageButton(image: heartImg) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.container.player.saveCurrentTrack()
                    self.updateNowPlayingButtons()
                }
            }
            likeBtn.isSelected = player.isCurrentTrackSaved
            buttons.append(likeBtn)
        }

        CPNowPlayingTemplate.shared.updateNowPlayingButtons(buttons)
    }

    func presentUpNextQueue() {
        let list = CPListTemplate(title: "คิวเพลงถัดไป", sections: buildUpNextSections())
        list.emptyViewTitleVariants = ["ยังไม่มีเพลงในคิวถัดไป"]
        list.emptyViewSubtitleVariants = ["เลือกเพลงจากแท็บ ล่าสุด หรือ เพลย์ลิสต์ เพื่อเริ่มเล่น"]
        self.upNextTemplate = list
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    private func pushNowPlayingIfNeeded() {
        if interfaceController.topTemplate !== CPNowPlayingTemplate.shared {
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }

    // MARK: - Section Builders

    private func buildRecentSections() -> [CPListSection] {
        var sections: [CPListSection] = []
        let player = container.player

        if player.sourceKind != .none {
            let resumeItem = CPListItem(
                text: player.nowPlayingTitle,
                detailText: player.isPlaying ? "กำลังเล่น • \(player.nowPlayingSubtitle)" : "หยุดชั่วคราว • \(player.nowPlayingSubtitle)",
                image: UIImage(systemName: player.isPlaying ? "waveform" : "play.circle.fill")
            )
            resumeItem.isPlaying = true
            resumeItem.playingIndicatorLocation = .trailing
            resumeItem.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    if !self.container.player.isPlaying {
                        self.container.player.play()
                    }
                    self.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            sections.append(CPListSection(items: [resumeItem], header: "กำลังเล่นอยู่", sectionIndexTitle: nil))
        }

        let recent = Array(container.historyStore.recentVideos.prefix(maxItemsPerList))
        if !recent.isEmpty {
            let items: [CPListItem] = recent.map { video in
                let subtitle = [video.channel, video.durationText].filter { !$0.isEmpty }.joined(separator: " • ")
                let item = CPListItem(
                    text: video.title,
                    detailText: subtitle.isEmpty ? "YouTube" : subtitle,
                    image: UIImage(systemName: "play.rectangle.fill")
                )
                item.isPlaying = (player.currentVideo?.id == video.id)
                item.playingIndicatorLocation = .trailing
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        guard let self else { completion(); return }
                        self.container.player.playVideo(video, openPlayer: false)
                        self.pushNowPlayingIfNeeded()
                        completion()
                    }
                }
                return item
            }
            sections.append(CPListSection(items: items, header: "ฟังล่าสุด", sectionIndexTitle: nil))
        }

        return sections
    }

    private func buildPlaylistsSections() -> [CPListSection] {
        let playlists = Array(container.playlistStore.playlists.prefix(maxItemsPerList))
        guard !playlists.isEmpty else { return [] }

        let items: [CPListItem] = playlists.map { pl in
            let item = CPListItem(
                text: pl.name,
                detailText: "\(pl.tracks.count) เพลง",
                image: UIImage(systemName: "music.note.list")
            )
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    self.pushPlaylistDetail(pl)
                    completion()
                }
            }
            return item
        }

        return [CPListSection(items: items)]
    }

    private func pushPlaylistDetail(_ playlist: MusicPlaylist) {
        let tracks = Array(playlist.tracks.prefix(maxItemsPerList))
        var sections: [CPListSection] = []

        if !tracks.isEmpty {
            let playAllItem = CPListItem(
                text: "เล่นทั้งหมด (\(playlist.tracks.count) เพลง)",
                detailText: container.settings.shuffleEnabled ? "โหมดสุ่มเพลงเปิดอยู่" : "เล่นเรียงตามลำดับ",
                image: UIImage(systemName: "play.fill")
            )
            playAllItem.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    self.container.playlistStore.selectPlaylist(playlist.id)
                    self.container.player.startPlaylistFrom(index: 0)
                    self.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            sections.append(CPListSection(items: [playAllItem]))

            let trackItems: [CPListItem] = tracks.enumerated().map { idx, track in
                let item = CPListItem(
                    text: track.title,
                    detailText: "#\(idx + 1)",
                    image: UIImage(systemName: "music.note")
                )
                let isCurrent = container.player.playlistPlaybackActive &&
                    container.playlistStore.activePlaylist.id == playlist.id &&
                    container.player.currentTrackIndex == idx
                item.isPlaying = isCurrent
                item.playingIndicatorLocation = .trailing
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        guard let self else { completion(); return }
                        self.container.playlistStore.selectPlaylist(playlist.id)
                        self.container.player.startPlaylistFrom(index: idx)
                        self.pushNowPlayingIfNeeded()
                        completion()
                    }
                }
                return item
            }
            sections.append(CPListSection(items: trackItems, header: "รายการเพลง", sectionIndexTitle: nil))
        }

        let detail = CPListTemplate(title: playlist.name, sections: sections)
        detail.emptyViewTitleVariants = ["เพลย์ลิสต์นี้ยังว่างอยู่"]
        detail.emptyViewSubtitleVariants = ["เพิ่มเพลงจากแอป KONG_TUBE บน iPhone"]
        interfaceController.pushTemplate(detail, animated: true, completion: nil)
    }

    private func buildOfflineSections() -> [CPListSection] {
        var sections: [CPListSection] = []
        let player = container.player

        let downloaded = Array(container.downloadManager.downloadedItems.prefix(maxItemsPerList))
        if !downloaded.isEmpty {
            let items: [CPListItem] = downloaded.map { dl in
                let item = CPListItem(
                    text: dl.title,
                    detailText: "\(dl.format) • \(dl.formattedSize)",
                    image: UIImage(systemName: dl.isVideo ? "film.fill" : "music.note")
                )
                item.isPlaying = (player.currentDownloadedItemId == dl.id)
                item.playingIndicatorLocation = .trailing
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        guard let self else { completion(); return }
                        self.container.player.playDownloadedItem(dl, openPlayer: false)
                        self.pushNowPlayingIfNeeded()
                        completion()
                    }
                }
                return item
            }
            sections.append(CPListSection(items: items, header: "ไฟล์ดาวน์โหลดออฟไลน์", sectionIndexTitle: nil))
        }

        let local = Array(player.localTracks.prefix(maxItemsPerList))
        if !local.isEmpty {
            let items: [CPListItem] = local.enumerated().map { idx, track in
                let item = CPListItem(
                    text: track.title,
                    detailText: "ไฟล์ในเครื่อง #\(idx + 1)",
                    image: UIImage(systemName: "folder.fill")
                )
                item.isPlaying = (player.sourceKind == .localFile && player.currentDownloadedItemId == nil && player.currentLocalIndex == idx)
                item.playingIndicatorLocation = .trailing
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        guard let self else { completion(); return }
                        self.container.player.playLocalTrack(at: idx)
                        self.pushNowPlayingIfNeeded()
                        completion()
                    }
                }
                return item
            }
            sections.append(CPListSection(items: items, header: "ไฟล์เพลงที่นำเข้า", sectionIndexTitle: nil))
        }

        return sections
    }

    private func buildRadioSections() -> [CPListSection] {
        let player = container.player
        let items: [CPListItem] = RadioStation.presets.map { station in
            let item = CPListItem(
                text: station.name,
                detailText: station.desc,
                image: UIImage(systemName: "dot.radiowaves.left.and.right")
            )
            item.isPlaying = (player.sourceKind == .radio && player.currentRadioStation?.id == station.id)
            item.playingIndicatorLocation = .trailing
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    self.container.player.playRadioStation(station)
                    self.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            return item
        }
        return [CPListSection(items: items, header: "สถานีวิทยุออนไลน์ 24 ชม.", sectionIndexTitle: nil)]
    }

    private func buildUpNextSections() -> [CPListSection] {
        let player = container.player
        let queue = Array(player.upNextQueue.prefix(maxItemsPerList))
        guard !queue.isEmpty else { return [] }

        let items: [CPListItem] = queue.map { video in
            let subtitle = [video.channel, video.durationText].filter { !$0.isEmpty }.joined(separator: " • ")
            let item = CPListItem(
                text: video.title,
                detailText: subtitle.isEmpty ? "YouTube" : subtitle,
                image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward")
            )
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    self.container.player.playFromUpNext(video)
                    self.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            return item
        }
        let header = player.activeYouTubePlaylistTitle ?? "เพลงถัดไป (Up Next)"
        return [CPListSection(items: items, header: header, sectionIndexTitle: nil)]
    }
}
