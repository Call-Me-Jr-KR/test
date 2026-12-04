import Foundation

enum ContentBlockerRules {
    static let shieldIdentifier = "kong-shield-rules-v2"
    static let noImagesIdentifier = "kong-noimg-v2"

    private static let coreAdHosts: [String] = [
        "doubleclick\\.net",
        "googlesyndication\\.com",
        "googleadservices\\.com",
        "adservice\\.google\\.com",
        "pagead2\\.googlesyndication\\.com",
        "tpc\\.googlesyndication\\.com",
        "2mdn\\.net",
        "moatads\\.com",
        "adsafeprotected\\.com",
        "amazon-adsystem\\.com",
        "adnxs\\.com",
        "criteo\\.com",
        "criteo\\.net",
        "taboola\\.com",
        "outbrain\\.com",
        "pubmatic\\.com",
        "rubiconproject\\.com",
        "openx\\.net",
        "casalemedia\\.com",
        "advertising\\.com",
        "adroll\\.com",
        "bidswitch\\.net",
        "popads\\.net",
        "popcash\\.net",
        "propellerads\\.com",
        "exoclick\\.com",
        "juicyads\\.com",
        "trafficjunky\\.net",
        "adsterra\\.com",
        "revcontent\\.com",
        "mgid\\.com",
        "zedo\\.com",
        "spotxchange\\.com",
        "smartadserver\\.com",
        "yieldmo\\.com",
        "sharethrough\\.com",
        "triplelift\\.com",
        "indexww\\.com",
        "lijit\\.com",
        "media\\.net",
        "adcolony\\.com",
        "applovin\\.com",
        "unityads\\.unity3d\\.com",
        "vungle\\.com",
        "inmobi\\.com",
        "adeventtracker\\.spotify\\.com",
        "ads-fa\\.spotify\\.com",
        "pixel\\.spotify\\.com"
    ]

    private static let coreAdPaths: [String] = [
        "^https?://([^/]*\\.)?youtube\\.com/pagead/",
        "^https?://([^/]*\\.)?youtube\\.com/api/stats/ads",
        "^https?://([^/]*\\.)?youtube\\.com/ptracking",
        "^https?://([^/]*\\.)?youtube\\.com/ad_data_204",
        "^https?://([^/]*\\.)?youtube\\.com/pcs/activeview",
        "^https?://play\\.google\\.com/log",
        "^https?://static\\.doubleclick\\.net/"
    ]

    private static let trackerHosts: [String] = [
        "google-analytics\\.com",
        "googletagmanager\\.com",
        "googletagservices\\.com",
        "analytics\\.google\\.com",
        "scorecardresearch\\.com",
        "quantserve\\.com",
        "hotjar\\.com",
        "clarity\\.ms",
        "mixpanel\\.com",
        "amplitude\\.com",
        "segment\\.io",
        "segment\\.com",
        "sentry\\.io",
        "newrelic\\.com",
        "nr-data\\.net",
        "bugsnag\\.com",
        "datadoghq\\.com",
        "connect\\.facebook\\.net",
        "pixel\\.facebook\\.com",
        "ads-twitter\\.com",
        "analytics\\.tiktok\\.com",
        "analytics\\.spotify\\.com",
        "branch\\.io",
        "app\\.link",
        "appsflyer\\.com",
        "adjust\\.com",
        "omtrdc\\.net",
        "demdex\\.net",
        "krxd\\.net",
        "bluekai\\.com",
        "fullstory\\.com",
        "mouseflow\\.com",
        "crazyegg\\.com",
        "heapanalytics\\.com"
    ]

    static func buildBuiltInShieldJSON(includeTrackers: Bool) -> String {
        buildShieldJSON(includeTrackers: includeTrackers, customDomains: [], otaRules: nil)
    }

    static func buildShieldJSON(
        includeTrackers: Bool,
        customDomains: [String],
        otaRules: OTAShieldRules? = nil
    ) -> String {
        var rules: [[String: Any]] = []

        for host in coreAdHosts {
            rules.append([
                "trigger": ["url-filter": "^https?://([a-z0-9-]+\\.)*\(host)/"],
                "action": ["type": "block"]
            ])
        }

        for path in coreAdPaths {
            rules.append([
                "trigger": ["url-filter": path],
                "action": ["type": "block"]
            ])
        }

        if includeTrackers {
            for host in trackerHosts {
                rules.append([
                    "trigger": ["url-filter": "^https?://([a-z0-9-]+\\.)*\(host)/"],
                    "action": ["type": "block"]
                ])
            }
        }

        // Merge OTA extra paths (strict WebKit Content Blocker DFA validation: no `|`, `{`, `}`, `(?`, `\d`, `\w`, `\s`)
        let forbiddenWebKitTokens = ["|", "{", "}", "(?", "\\d", "\\D", "\\w", "\\W", "\\s", "\\S", "\\b"]
        for rawPath in (otaRules?.extraAdPaths ?? []) {
            let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty,
                  path.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 32 && $0.value <= 126 }),
                  !forbiddenWebKitTokens.contains(where: { path.contains($0) }),
                  (try? NSRegularExpression(pattern: path)) != nil else { continue }
            rules.append([
                "trigger": ["url-filter": path],
                "action": ["type": "block"]
            ])
        }

        // Merge OTA extra hosts + user custom blocked domains (sanitized to strict ASCII host regex, NO `|`!)
        var allDynamicDomains = customDomains
        allDynamicDomains.append(contentsOf: otaRules?.extraAdHosts ?? [])
        if includeTrackers {
            allDynamicDomains.append(contentsOf: otaRules?.extraTrackerHosts ?? [])
        }

        var seenDomains = Set<String>()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        for raw in allDynamicDomains {
            var cleaned = raw
                .lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
                .split(separator: "/").first.map(String.init) ?? ""
            if cleaned.hasPrefix("*.") {
                cleaned = String(cleaned.dropFirst(2))
            }
            cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))

            guard !cleaned.isEmpty,
                  cleaned.contains("."),
                  cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  !seenDomains.contains(cleaned) else { continue }

            let labels = cleaned.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count >= 2,
                  labels.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-") }) else { continue }

            seenDomains.insert(cleaned)
            let escaped = cleaned.replacingOccurrences(of: ".", with: "\\.")
            // WebKit Content Blocker does NOT support `|` alternation; use `[:/]` (HTTP/HTTPS URLs always normalize with `/`)
            rules.append([
                "trigger": ["url-filter": "^https?://([a-z0-9-]+\\.)*\(escaped)[:/]"],
                "action": ["type": "block"]
            ])
        }

        if let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "[]"
    }

    static let noImagesJSON: String = """
    [
      {
        "trigger": {
          "url-filter": "^https?://.*",
          "resource-type": ["image"]
        },
        "action": {
          "type": "block"
        }
      }
    ]
    """
}
