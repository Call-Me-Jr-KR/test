import Foundation

enum ContentBlockerRules {
    static let adBlockIdentifier = "litetune-adblock-v1"
    static let noImagesIdentifier = "litetune-noimg-v1"

    static let adBlockJSON: String = {
        let blockedHosts = [
            "doubleclick\\.net",
            "googlesyndication\\.com",
            "googleadservices\\.com",
            "adservice\\.google\\.com",
            "google-analytics\\.com",
            "googletagmanager\\.com",
            "googletagservices\\.com",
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
            "scorecardresearch\\.com",
            "quantserve\\.com",
            "hotjar\\.com",
            "clarity\\.ms",
            "mixpanel\\.com",
            "amplitude\\.com",
            "segment\\.io",
            "sentry\\.io",
            "connect\\.facebook\\.net",
            "pixel\\.facebook\\.com",
            "ads-twitter\\.com",
            "analytics\\.tiktok\\.com",
            "adeventtracker\\.spotify\\.com",
            "ads-fa\\.spotify\\.com",
            "analytics\\.spotify\\.com"
        ]

        let blockedPaths = [
            "^https?://([^/]*\\.)?youtube\\.com/pagead/",
            "^https?://([^/]*\\.)?youtube\\.com/api/stats/ads",
            "^https?://([^/]*\\.)?youtube\\.com/ptracking",
            "^https?://([^/]*\\.)?youtube\\.com/get_midroll_info",
            "^https?://([^/]*\\.)?youtube\\.com/youtubei/v1/log_event",
            "^https?://play\\.google\\.com/log"
        ]

        var rules: [[String: Any]] = []
        for host in blockedHosts {
            rules.append([
                "trigger": ["url-filter": "^https?://([a-z0-9-]+\\.)*\(host)/"],
                "action": ["type": "block"]
            ])
        }
        for path in blockedPaths {
            rules.append([
                "trigger": ["url-filter": path],
                "action": ["type": "block"]
            ])
        }

        if let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "[]"
    }()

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
