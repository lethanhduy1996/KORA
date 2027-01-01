import Foundation

// A provisioning profile is an allowlist. Never carry another team's
// groups across, infer extra groups, or turn a profile wildcard into a claim.
struct KoraGrantPlan {
    let values: [String: Any]
    let skipped: [String]
    static let appKey = "application-identifier"
    static let teamKey = "com.apple.developer.team-identifier"
    static let groupsKey = "keychain-access-groups"

    private static func matches(_ value: String, _ rule: String) -> Bool {
        guard !value.isEmpty, !value.contains("*") else { return false }
        if value == rule { return true }
        guard rule == "*" || rule.hasSuffix(".*") else { return false }
        let prefix = String(rule.dropLast())
        return value.hasPrefix(prefix) && value.count > prefix.count
    }

    static func resolve(permitted: [String: Any], prefixes: [String], teams: [String],
                        bundle: String, requested: [String: Any], custom: [String: Any]) throws -> Self {
        let raw = (permitted[appKey] ?? permitted["com.apple.application-identifier"]) as? String
        guard let rule = KoraBundleRule(raw, prefixes: prefixes, teams: teams),
              rule.accepts(bundle), let prefix = raw?.split(separator: ".").first,
              let team = teams.first, !team.isEmpty,
              (permitted[teamKey] as? String ?? team) == team else {
            throw KoraToolError("Bundle ID hoặc Team ID không khớp với mobileprovision.")
        }
        let appID = String(prefix) + "." + bundle
        var output: [String: Any] = [appKey: appID, teamKey: team]
        var dropped = Set<String>()
        var input = requested
        input.merge(custom) { _, replacement in replacement }
        if let permittedGroups = permitted[groupsKey] as? [String],
           permittedGroups.contains(where: { matches(appID, $0) }) {
            output[groupsKey] = [appID]
        }
        for (key, value) in input {
            if [appKey, "com.apple.application-identifier", teamKey].contains(key) { continue }
            guard let allowed = permitted[key] else { dropped.insert(key); continue }
            if let strings = value as? [String] {
                let rules = allowed as? [String] ?? (allowed as? String).map { [$0] } ?? []
                var selection = output[key] as? [String] ?? []
                for item in strings {
                    if rules.contains(where: { matches(item, $0) }) {
                        if !selection.contains(item) { selection.append(item) }
                    } else { dropped.insert(key) }
                }
                if !selection.isEmpty { output[key] = selection }
            } else if let text = value as? String, let pattern = allowed as? String {
                if matches(text, pattern) { output[key] = text }
                else if ["aps-environment", "com.apple.developer.aps-environment"].contains(key),
                        ["development","production"].contains(pattern) { output[key] = pattern }
                else { dropped.insert(key) }
            } else if let a = value as? NSNumber, let b = allowed as? NSNumber, a == b {
                output[key] = b
            } else if let a = value as? NSDictionary, let b = allowed as? NSDictionary, a == b {
                output[key] = b
            } else { dropped.insert(key) }
        }
        return Self(values: output, skipped: dropped.sorted())
    }
}
