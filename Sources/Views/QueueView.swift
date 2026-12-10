import SwiftUI

struct QueueView: View {
    @ObservedObject var player: PlayerController

    private let bgDark = Color(red: 14/255, green: 14/255, blue: 16/255)
    private let bgCard = Color(red: 24/255, green: 24/255, blue: 28/255)
    private let bgChip = Color(red: 38/255, green: 38/255, blue: 42/255)
    private let crimson = Color(red: 249/255, green: 36/255, blue: 60/255)
    private let textMuted = Color(red: 165/255, green: 165/255, blue: 170/255)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("คิวเพลงที่กำลังเล่น")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                if !player.upNextQueue.isEmpty {
                    Button("ล้างคิว") {
                        player.upNextQueue.removeAll()
                        player.showToast("ล้างคิวเพลงแล้ว")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(textMuted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if let cur = player.currentTrack {
                Button { player.showPlayerSheet = true } label: {
                    HStack(spacing: 12) {
                        if let art = player.currentArtwork {
                            Image(uiImage: art)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 42)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(crimson)
                                .frame(width: 64, height: 42)
                                .overlay(Image(systemName: "waveform").foregroundColor(.white))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("กำลังเล่นตอนนี้")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(crimson)
                            Text(cur.title)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(cur.channel.isEmpty ? "YouTube" : cur.channel)
                                .font(.system(size: 11.5))
                                .foregroundColor(textMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(bgCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            if player.upNextQueue.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "music.note.list")
                        .font(.system(size: 38))
                        .foregroundColor(textMuted.opacity(0.6))
                    Text("ยังไม่มีเพลงในคิวถัดไป")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(textMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List {
                    ForEach(player.upNextQueue) { item in
                        Button { player.playFromQueue(item) } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: URL(string: item.thumbnailUrl)) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Rectangle().fill(bgChip)
                                    }
                                }
                                .frame(width: 58, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(item.channel)
                                        .font(.system(size: 11))
                                        .foregroundColor(textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                        .listRowBackground(bgDark)
                    }
                    .onDelete { player.upNextQueue.remove(atOffsets: $0) }
                    .onMove { player.upNextQueue.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(bgDark)
    }
}
