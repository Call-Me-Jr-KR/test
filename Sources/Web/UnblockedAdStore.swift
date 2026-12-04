import Foundation

struct DetectedAdLeak: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: String        // "DOM-AD", "NET-LEAK", "VIDEO-LEAK", "SPONSOR-BADGE"
    var pageHost: String
    var pageUrl: String
    var selector: String    // CSS selector for DOM leaks
    var domain: String      // Hostname for network leaks
    var sampleText: String  // Short preview of ad text/URL
    var hitCount: Int = 1
    var firstSeen: Date = Date()
    var lastSeen: Date = Date()
    var isQuickBlocked: Bool = false
}

@MainActor
final class UnblockedAdStore: ObservableObject {
    @Published var leaks: [DetectedAdLeak] = []

    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.fileURL = docs.appendingPathComponent("unblocked_ads.json")
        load()
    }

    var activeLeakCount: Int {
        leaks.filter { !$0.isQuickBlocked }.count
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        if let decoded = try? isoDecoder.decode([DetectedAdLeak].self, from: data) {
            leaks = decoded
        } else if let legacy = try? JSONDecoder().decode([DetectedAdLeak].self, from: data) {
            leaks = legacy
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(leaks) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func recordLeak(
        kind: String,
        pageHost: String,
        pageUrl: String,
        selector: String,
        domain: String,
        sampleText: String
    ) {
        let normSelector = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        let normDomain = domain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normHost = pageHost.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let keyTarget = normDomain.isEmpty ? normSelector : normDomain
        guard !keyTarget.isEmpty else { return }

        if let idx = leaks.firstIndex(where: {
            $0.kind == kind &&
            $0.pageHost == normHost &&
            ($0.domain == normDomain && $0.selector == normSelector)
        }) {
            leaks[idx].hitCount += 1
            leaks[idx].lastSeen = Date()
            if !sampleText.isEmpty {
                leaks[idx].sampleText = String(sampleText.prefix(140))
            }
            let updated = leaks.remove(at: idx)
            leaks.insert(updated, at: 0)
        } else {
            let entry = DetectedAdLeak(
                kind: kind,
                pageHost: normHost,
                pageUrl: String(pageUrl.prefix(220)),
                selector: String(normSelector.prefix(180)),
                domain: String(normDomain.prefix(120)),
                sampleText: String(sampleText.prefix(140))
            )
            leaks.insert(entry, at: 0)
            if leaks.count > 120 {
                leaks.removeLast(leaks.count - 120)
            }
        }
        save()
    }

    func markQuickBlocked(_ id: UUID) {
        if let idx = leaks.firstIndex(where: { $0.id == id }) {
            leaks[idx].isQuickBlocked = true
            save()
        }
    }

    func removeLeak(_ id: UUID) {
        leaks.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        leaks.removeAll()
        save()
    }

    func copyableReportText() -> String {
        guard !leaks.isEmpty else { return "KONG_TUBE Leak Report: ไม่พบโฆษณาหลุด" }
        var lines: [String] = [
            "=== KONG_TUBE Unblocked Ad Leak Report (\(leaks.count) items) ==="
        ]
        for (i, item) in leaks.prefix(50).enumerated() {
            let target = item.domain.isEmpty ? item.selector : item.domain
            let status = item.isQuickBlocked ? "[QuickBlocked]" : "[OPEN]"
            lines.append("\(i + 1). \(status) [\(item.kind)] ×\(item.hitCount) on \(item.pageHost)")
            lines.append("   Target: \(target)")
            if !item.sampleText.isEmpty {
                lines.append("   Sample: \(item.sampleText)")
            }
        }
        return lines.joined(separator: "\n")
    }

    func exportReportFileURL() -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(leaks) else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("kong-unblocked-ads-report.json")
        do {
            try data.write(to: out, options: .atomic)
            return out
        } catch {
            return nil
        }
    }
}
