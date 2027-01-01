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
        let scope = try KoraProfileScope(permitted: permitted, prefixes: prefixes, teams: teams)
        try scope.require(bundle)
        let team = scope.team
        let appID = scope.prefix + "." + bundle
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

// App ID prefixes can differ from Team IDs, especially for older accounts.
struct KoraProfileScope {
    let rule: KoraBundleRule
    let prefix: String
    let team: String

    init(permitted: [String: Any], prefixes: [String], teams: [String]) throws {
        let claimed = permitted[KoraGrantPlan.teamKey]
        guard let team = (claimed == nil ? teams.first : claimed as? String), !team.isEmpty, teams.contains(team) else {
            throw KoraToolError("Team ID trong quyền ký không khớp với TeamIdentifier của hồ sơ. Hãy nhập lại đúng mobileprovision.")
        }
        guard let value = (permitted[KoraGrantPlan.appKey] ?? permitted["com.apple.application-identifier"]) as? String else {
            throw KoraToolError("Hồ sơ thiếu application-identifier. Hãy chọn hồ sơ khác.")
        }
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rule = KoraBundleRule(raw, prefixes: prefixes, teams: teams),
              let dot = raw.firstIndex(of: ".") else {
            throw KoraToolError("Tiền tố App ID hoặc định dạng application-identifier trong hồ sơ không hợp lệ.")
        }
        self.rule = rule
        self.prefix = String(raw[..<dot])
        self.team = team
    }

    func require(_ id: String) throws {
        guard KoraBundleRule.valid(id) else {
            throw KoraToolError("Bundle ID “\(id)” không hợp lệ. Kiểm tra lại mục Định danh.")
        }
        guard rule.accepts(id) else {
            throw KoraToolError("Hồ sơ cho phép “\(rule.pattern)”. Ứng dụng đang dùng “\(id)”.")
        }
    }

    func copyID(for id: String, excluding host: String?) -> String? {
        guard !rule.wildcard, !rule.accepts(id), rule.pattern.lowercased() != host?.lowercased() else { return nil }
        return rule.pattern
    }

    static func remap(_ id: String, from original: String, to target: String) -> String {
        guard !original.isEmpty, id.hasPrefix(original + ".") else { return id }
        return target + String(id.dropFirst(original.count))
    }
}
