import Foundation

/// Scope the explicit diagnostic to the initial home network and paired phone.
enum WifiJoinProbePolicy {
    static func permits(mode: String, current: String?, home: String, hotspot: String) -> Bool {
        guard !home.isEmpty, !hotspot.isEmpty, home != hotspot else { return false }
        if mode == "restore-home" || mode == "restore-hotspot" { return true }
        guard let current else { return false }
        switch mode {
        case "inspect": return current == home || current == hotspot
        case "hotspot": return current == home
        case "home": return current == hotspot
        case "restore-home", "restore-hotspot": return true
        default: return false
        }
    }
}
