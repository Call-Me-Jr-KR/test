import SwiftUI

struct DownloadsSheetView: View {
    @ObservedObject var player: NativePlayerController
    @ObservedObject var downloadManager: DownloadManager
    var initialSource: DownloadSource = .youtube
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSource: DownloadSource = .youtube

    private let bgDark = Color(red: 13/255, green: 13/255, blue: 15/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 44/255)
    private let border = Color(red: 48/255, green: 48/255, blue: 56/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let crimsonBg = Color(red: 56/255, green: 20/255, blue: 25/255)
    private let emeraldBg = Color(red: 22/255, green: 54/255, blue: 34/255)
    private let emeraldFg = Color(red: 74/255, green: 222/255, blue: 128/255)
    private let blueBg = Color(red: 22/255, green: 44/255, blue: 72/255)
    private let blueFg = Color(red: 96/255, green: 165/255, blue: 250/255)
    private let textMuted = Color(red: 170/255, green: 170/255, blue: 170/255)

    private var filteredActive: [ActiveDownloadItem] {
        downloadManager.activeItems(for: selectedSource)
    }

    private var filteredDownloaded: [DownloadedMediaItem] {
        downloadManager.items(for: selectedSource)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Separate Source Tabs: YouTube vs Browser
                HStack(spacing: 8) {
                    sourceTabButton(
                        source: .youtube,
                        title: "YouTube",
                        icon: "play.rectangle.fill",
                        count: downloadManager.items(for: .youtube).count,
                        activeCount: downloadManager.activeItems(for: .youtube).count,
                        accentBg: crimson,
                        accentFg: .white
                    )
                    sourceTabButton(
                        source: .browser,
                        title: "Browser",
                        icon: "safari.fill",
                        count: downloadManager.items(for: .browser).count,
                        activeCount: downloadManager.activeItems(for: .browser).count,
                        accentBg: blueFg,
                        accentFg: .black
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(bgDark)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(border).frame(height: 0.7)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let status = downloadManager.lastStatusMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundColor(emeraldFg)
                                Text(status)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(2)
                                Spacer()
                            }
                            .padding(10)
                            .background(emeraldBg.opacity(0.65))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        // Active downloads for selected source
                        if !filteredActive.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("กำลังดาวน์โหลด (\(filteredActive.count))")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(textMuted)

                                ForEach(filteredActive) { dl in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 8) {
                                            formatBadge(dl.format)
                                            Text(dl.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Button {
                                                downloadManager.cancelDownload(id: dl.id)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundColor(textMuted)
                                            }
                                        }

                                        ProgressView(value: dl.progress)
                                            .tint(dl.format == "MP4" ? crimson : emeraldFg)

                                        Text(dl.statusText)
                                            .font(.system(size: 11))
                                            .foregroundColor(textMuted)
                                    }
                                    .padding(12)
                                    .background(bgCard)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
                                }
                            }
                        }

                        // Downloaded offline library for selected source
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(selectedSource == .youtube
                                     ? "ไฟล์จาก YouTube (\(filteredDownloaded.count))"
                                     : "ไฟล์จากเว็บเบราว์เซอร์ (\(filteredDownloaded.count))")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(textMuted)
                                Spacer()
                            }

                            if filteredDownloaded.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: selectedSource == .youtube ? "play.rectangle" : "safari")
                                        .font(.system(size: 38))
                                        .foregroundColor(textMuted.opacity(0.6))
                                    Text(selectedSource == .youtube
                                         ? "ยังไม่มีไฟล์ที่ดาวน์โหลดจาก YouTube"
                                         : "ยังไม่มีวิดีโอที่ดาวน์โหลดจาก Browser")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(textMuted)
                                    Text(selectedSource == .youtube
                                         ? "กดปุ่ม ⋯ บนคลิปหน้า Home หรือกดปุ่มโหลดเสียง/MP4 ในหน้า Full Player"
                                         : "เปิดเว็บในแท็บ Browser แล้วแตะปุ่มแดง \"โหลดวิดีโอ\" มุมขวาล่าง")
                                        .font(.system(size: 12))
                                        .foregroundColor(textMuted.opacity(0.8))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 16)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 44)
                                .background(bgCard)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            } else {
                                ForEach(filteredDownloaded) { item in
                                    HStack(spacing: 10) {
                                        Button {
                                            player.playDownloadedItem(item)
                                            dismiss()
                                        } label: {
                                            HStack(spacing: 10) {
                                                ZStack {
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .fill(item.isVideo ? crimsonBg : emeraldBg)
                                                        .frame(width: 44, height: 44)
                                                    Image(systemName: item.isVideo ? "film.fill" : "music.note")
                                                        .font(.system(size: 18, weight: .bold))
                                                        .foregroundColor(item.isVideo ? crimson : emeraldFg)
                                                }

                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(item.title)
                                                        .font(.system(size: 13.5, weight: .semibold))
                                                        .foregroundColor(.white)
                                                        .lineLimit(1)
                                                    HStack(spacing: 6) {
                                                        formatBadge(item.format)
                                                        Text(item.formattedSize)
                                                            .font(.system(size: 11))
                                                            .foregroundColor(textMuted)
                                                        Text("• ออฟไลน์")
                                                            .font(.system(size: 10.5))
                                                            .foregroundColor(emeraldFg)
                                                    }
                                                }
                                                Spacer()
                                            }
                                        }

                                        ShareLink(item: downloadManager.fileURL(for: item)) {
                                            Image(systemName: "square.and.arrow.up")
                                                .font(.system(size: 14, weight: .semibold))
                                                .frame(width: 34, height: 34)
                                                .background(bgChip)
                                                .foregroundColor(blueFg)
                                                .clipShape(Circle())
                                        }

                                        Button {
                                            downloadManager.deleteItem(item)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 13))
                                                .frame(width: 34, height: 34)
                                                .background(crimsonBg)
                                                .foregroundColor(crimson)
                                                .clipShape(Circle())
                                        }
                                    }
                                    .padding(10)
                                    .background(bgCard)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 0.8))
                                }
                            }
                        }

                        // Exact iPhone Files folder location per source
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundColor(selectedSource == .youtube ? crimson : blueFg)
                            Text("โฟลเดอร์ในแอป Files: On My iPhone → KONG_TUBE → Downloads → \(selectedSource.folderName)")
                                .font(.system(size: 11))
                                .foregroundColor(textMuted)
                        }
                        .padding(11)
                        .background(bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(14)
                }
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("ไฟล์ที่ดาวน์โหลด")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("เสร็จสิ้น") { dismiss() }
                        .foregroundColor(.white)
                }
            }
            .onAppear {
                selectedSource = initialSource
            }
        }
        .preferredColorScheme(.dark)
    }

    private func sourceTabButton(
        source: DownloadSource,
        title: String,
        icon: String,
        count: Int,
        activeCount: Int,
        accentBg: Color,
        accentFg: Color
    ) -> some View {
        let selected = selectedSource == source
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedSource = source
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                Text("\(title) (\(count))")
                    .font(.system(size: 13, weight: .bold))
                if activeCount > 0 {
                    Text("+\(activeCount)")
                        .font(.system(size: 9.5, weight: .heavy))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.35))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(selected ? accentBg : bgCard)
            .foregroundColor(selected ? accentFg : textMuted)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.clear : border, lineWidth: 1)
            )
        }
    }

    private func formatBadge(_ format: String) -> some View {
        let isVid = format.uppercased() == "MP4" || format.uppercased() == "MOV"
        return Text(format.uppercased())
            .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(isVid ? crimsonBg : emeraldBg)
            .foregroundColor(isVid ? crimson : emeraldFg)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
