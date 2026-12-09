import Foundation

struct VideoVoteStats: Equatable {
    let videoId: String
    let likes: Int
    let dislikes: Int
    let rating: Double

    var formattedLikes: String { Self.compactCount(likes) }
    var formattedDislikes: String { Self.compactCount(dislikes) }

    var likePercentText: String {
        let total = likes + dislikes
        guard total > 0 else { return "" }
        let pct = Int((Double(likes) / Double(total) * 100.0).rounded())
        return "\(pct)%"
    }

    private static func compactCount(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000.0)
        }
        if value >= 1_000 {
            return String(format: "%.1fK", Double(value) / 1_000.0)
        }
        return "\(max(0, value))"
    }
}

enum VideoStatsService {
    /// Fetches community like/dislike counts from Return YouTube Dislike public API.
    static func fetchVotes(videoId: String) async -> VideoVoteStats? {
        guard videoId.count == 11,
              let url = URL(string: "https://returnyoutubedislikeapi.com/votes?videoId=\(videoId)") else {
            return nil
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("KONG_TUBE-iOS/2.5", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let likes = (json["likes"] as? Int) ?? Int((json["likes"] as? Double) ?? 0)
        let dislikes = (json["dislikes"] as? Int) ?? Int((json["dislikes"] as? Double) ?? 0)
        let rating = (json["rating"] as? Double) ?? 0
        guard likes > 0 || dislikes > 0 else { return nil }

        return VideoVoteStats(
            videoId: videoId,
            likes: likes,
            dislikes: dislikes,
            rating: rating
        )
    }
}
