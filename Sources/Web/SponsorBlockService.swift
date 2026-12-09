import Foundation

struct SponsorSegment: Identifiable, Equatable {
    let id: String
    let startTime: Double
    let endTime: Double
    let category: String

    var thaiCategoryLabel: String {
        switch category {
        case "sponsor": return "ช่วงสปอนเซอร์"
        case "music_offtopic": return "ช่วงพูดนอกเรื่องใน MV"
        case "intro": return "ช่วงอินโทร"
        case "outro": return "ช่วงท้ายคลิป"
        case "selfpromo": return "ช่วงโปรโมท"
        default: return "ช่วงนอกเรื่อง"
        }
    }
}

enum SponsorBlockService {
    private static let allCategories = ["sponsor", "music_offtopic", "intro", "outro", "selfpromo"]
    private static let sponsorOnlyCategories = ["sponsor", "selfpromo"]

    static func fetchSegments(videoId: String, includeNonMusic: Bool = true) async -> [SponsorSegment] {
        guard videoId.count == 11 else { return [] }
        let activeCategories = includeNonMusic ? allCategories : sponsorOnlyCategories
        var comps = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments")
        let catsJson = includeNonMusic
            ? "[\"sponsor\",\"music_offtopic\",\"intro\",\"outro\",\"selfpromo\"]"
            : "[\"sponsor\",\"selfpromo\"]"
        comps?.queryItems = [
            URLQueryItem(name: "videoID", value: videoId),
            URLQueryItem(name: "categories", value: catsJson)
        ]
        guard let url = comps?.url else { return [] }

        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue("KONG_TUBE-iOS/2.5", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        var segments: [SponsorSegment] = []
        for entry in arr {
            guard let seg = entry["segment"] as? [Double], seg.count == 2,
                  let cat = entry["category"] as? String,
                  activeCategories.contains(cat) else { continue }
            let start = seg[0]
            let end = seg[1]
            guard start.isFinite, end.isFinite, end - start >= 1.5 else { continue }
            let uuid = (entry["UUID"] as? String) ?? "\(cat)_\(Int(start))_\(Int(end))"
            segments.append(SponsorSegment(id: uuid, startTime: start, endTime: end, category: cat))
        }
        return segments.sorted { $0.startTime < $1.startTime }
    }
}
