//
//  KoraEntitlementRules.swift
//  KORA
//
//  Lõi dựng bộ quyền (entitlements) ĐẦY ĐỦ khi ký ứng dụng. Chỉ dùng Foundation
//  để chạy được test tự động trong CI (xem .github/workflows/vietsign-ipa.yml).
//
//  Quy tắc:
//  - Lấy toàn bộ quyền của hồ sơ cấp phép (chứng chỉ) làm gốc.
//  - Điền dấu sao "*" bằng Bundle ID thật (trừ khóa tên miền như associated-domains).
//  - application-identifier / com.apple.application-identifier luôn là
//    "<TeamID>.<BundleID>"; team-identifier luôn theo Team ID chứng chỉ.
//  - keychain-access-groups: giữ nhóm của hồ sơ, gộp nhóm của binary gốc
//    (đổi tiền tố Team ID cũ sang Team ID của chứng chỉ), bỏ nhóm sai định dạng.
//  - Các quyền dạng mảng khác của binary chỉ gộp khi hồ sơ cho phép (dấu sao).
//  - Quyền người dùng tự nạp ghi đè lên trên, vẫn chuẩn hoá dấu sao + Team ID.
//

import Foundation

enum KoraEntitlementRules {
    struct Result {
        let entitlements: [String: Any]
        let teamIdentifier: String?
    }

    static let teamPattern = "^[A-Z0-9]{10}$"
    static let identifierKeys = [
        "application-identifier",
        "com.apple.application-identifier"
    ]
    static let wildcardSkipKeys: Set<String> = [
        "com.apple.developer.associated-domains"
    ]
    private static let keychainKey = "keychain-access-groups"

    // MARK: - Dựng bộ quyền

    static func build(
        profile: [String: Any],
        binary: [String: Any],
        user: [String: Any],
        bundleIdentifier: String,
        teamCandidates: [String],
        mergeBinary: Bool
    ) -> Result {
        let team = teamIdentifier(candidates: teamCandidates, entitlements: profile)
        var result: [String: Any] = [:]

        // 1) Toàn bộ quyền trong hồ sơ cấp phép.
        for (key, value) in profile {
            let filled = resolve(value, forKey: key, bundleID: bundleIdentifier)
            result[key] = translatesTeamPrefix(filled, team: team)
        }

        // 2) application-identifier trỏ đúng Team ID + Bundle ID thật.
        if let team {
            if !bundleIdentifier.isEmpty {
                for key in identifierKeys where result[key] != nil {
                    result[key] = "\(team).\(bundleIdentifier)"
                }
                if result["application-identifier"] == nil {
                    result["application-identifier"] = "\(team).\(bundleIdentifier)"
                }
            }
            result["com.apple.developer.team-identifier"] = team
        }

        // 3) keychain-access-groups: nhóm của hồ sơ + nhóm của binary gốc.
        let hasKeychain = result[keychainKey] != nil || (mergeBinary && binary[keychainKey] != nil)
        var keychain = strings(result[keychainKey])
        if mergeBinary, hasKeychain {
            for group in strings(binary[keychainKey]) {
                let filled = group.replacingOccurrences(of: "*", with: bundleIdentifier)
                let translated = translatedTeamPrefix(filled, team: team)
                if !keychain.contains(translated) { keychain.append(translated) }
            }
        }
        keychain = keychain.filter { isValidKeychainGroup($0) }
        if hasKeychain {
            result[keychainKey] = keychain
        }

        // 4) Quyền dạng mảng khác của binary: chỉ gộp khi hồ sơ cho phép bằng dấu sao.
        if mergeBinary {
            for (key, value) in binary where key != keychainKey {
                guard
                    let profileValue = profile[key],
                    containsWildcard(profileValue),
                    let profileList = result[key] as? [Any],
                    let binaryList = value as? [Any]
                else { continue }

                var merged = profileList
                for item in binaryList {
                    let filled = resolve(item, forKey: key, bundleID: bundleIdentifier)
                    let normalized = translatesTeamPrefix(filled, team: team)
                    if !merged.contains(where: { equal($0, normalized) }) {
                        merged.append(normalized)
                    }
                }
                result[key] = merged
            }
        }

        // 5) Quyền người dùng tự nạp: ghi đè, vẫn chuẩn hoá.
        for (key, value) in user {
            let filled = resolve(value, forKey: key, bundleID: bundleIdentifier)
            result[key] = translatesTeamPrefix(filled, team: team)
        }

        return Result(entitlements: result, teamIdentifier: team)
    }

    // MARK: - Team ID

    static func teamIdentifier(candidates: [String], entitlements: [String: Any]) -> String? {
        for candidate in candidates {
            if let team = validTeam(candidate) { return team }
        }
        for key in identifierKeys {
            if let identifier = entitlements[key] as? String,
               let prefix = identifier.split(separator: ".", maxSplits: 1).first.map(String.init),
               let team = validTeam(prefix) {
                return team
            }
        }
        return nil
    }

    static func validTeam(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: teamPattern, options: .regularExpression) != nil ? trimmed : nil
    }

    // MARK: - Tiện ích

    static func strings(_ value: Any?) -> [String] {
        if let list = value as? [Any] {
            return list.compactMap { $0 as? String }
        }
        if let single = value as? String {
            return [single]
        }
        return []
    }

    static func containsWildcard(_ value: Any) -> Bool {
        if let string = value as? String {
            return string.contains("*")
        }
        if let list = value as? [Any] {
            return list.contains { containsWildcard($0) }
        }
        if let dictionary = value as? [String: Any] {
            return dictionary.values.contains { containsWildcard($0) }
        }
        return false
    }

    /// Điền dấu sao bằng Bundle ID (bỏ qua khóa tên miền).
    static func resolve(_ value: Any, forKey key: String, bundleID: String) -> Any {
        if wildcardSkipKeys.contains(key) { return value }
        return replacingWildcard(value, bundleID: bundleID)
    }

    static func replacingWildcard(_ value: Any, bundleID: String) -> Any {
        if let string = value as? String {
            return string.replacingOccurrences(of: "*", with: bundleID)
        }
        if let list = value as? [Any] {
            return list.map { replacingWildcard($0, bundleID: bundleID) }
        }
        if let dictionary = value as? [String: Any] {
            return dictionary.mapValues { replacingWildcard($0, bundleID: bundleID) }
        }
        return value
    }

    static func translatesTeamPrefix(_ value: Any, team: String?) -> Any {
        if let string = value as? String {
            return translatedTeamPrefix(string, team: team)
        }
        if let list = value as? [Any] {
            return list.map { translatesTeamPrefix($0, team: team) }
        }
        if let dictionary = value as? [String: Any] {
            return dictionary.mapValues { translatesTeamPrefix($0, team: team) }
        }
        return value
    }

    /// "ABCDE12345.com.foo" -> "<team>.com.foo"
    static func translatedTeamPrefix(_ value: String, team: String?) -> String {
        guard let team, let dot = value.firstIndex(of: ".") else { return value }
        let prefix = String(value[..<dot])
        guard prefix != team, prefix.range(of: teamPattern, options: .regularExpression) != nil else {
            return value
        }
        return team + String(value[dot...])
    }

    /// keychain-access-groups chỉ hợp lệ khi có tiền tố Team ID (10 ký tự) + dấu chấm.
    static func isValidKeychainGroup(_ value: String) -> Bool {
        guard let dot = value.firstIndex(of: ".") else { return false }
        let prefix = String(value[..<dot])
        return prefix.range(of: teamPattern, options: .regularExpression) != nil
    }

    static func equal(_ lhs: Any, _ rhs: Any) -> Bool {
        (lhs as AnyObject).isEqual(rhs as AnyObject)
    }
}
