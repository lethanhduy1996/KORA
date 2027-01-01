//
//  KoraEntitlements.swift
//  KORA
//
//  Phần đọc/ghi dữ liệu cho việc ký: quyền trong hồ sơ cấp phép (chứng chỉ),
//  quyền đang nhúng trong binary của app, quyền người dùng tự nạp, và ghi plist
//  tạm để zsign nhúng vào bản ký. Toàn bộ quy tắc gộp nằm ở
//  KoraEntitlementRules (thuần Foundation, có test trong CI).
//

import Foundation
import UIKit

enum KoraEntitlements {
    struct Built {
        let dictionary: [String: Any]
        let profileKeys: Int
        let totalKeys: Int
        let teamIdentifier: String?
    }

    // MARK: - Đọc dữ liệu

    /// Entitlements đang nhúng trong binary của app (nếu có).
    static func binary(of app: URL) -> [String: Any] {
        guard
            let executable = Bundle(url: app)?.executableURL,
            let data = LCGetMachOEntitlements(executable.path),
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
            let dictionary = plist as? [String: Any]
        else { return [:] }
        return dictionary
    }

    /// Entitlements người dùng tự nạp.
    static func file(at url: URL?) -> [String: Any] {
        guard let url, let dictionary = NSDictionary(contentsOf: url) as? [String: Any] else {
            return [:]
        }
        return dictionary
    }

    /// Toàn bộ quyền trong hồ sơ cấp phép (chứng chỉ).
    static func profileDictionary(_ profile: Certificate?) -> [String: Any] {
        guard let profile, let entitlements = profile.Entitlements else { return [:] }
        return entitlements.mapValues { $0.value }
    }

    /// Ứng viên Team ID lấy từ hồ sơ cấp phép.
    static func teamCandidates(_ profile: Certificate?) -> [String] {
        guard let profile else { return [] }
        return profile.TeamIdentifier + (profile.ApplicationIdentifierPrefix ?? [])
    }

    // MARK: - Dựng bộ quyền

    static func build(
        profile: Certificate?,
        binary: [String: Any],
        user: [String: Any],
        bundleIdentifier: String,
        mergeBinary: Bool
    ) -> Built {
        let profileEntitlements = profileDictionary(profile)
        let rules = KoraEntitlementRules.build(
            profile: profileEntitlements,
            binary: binary,
            user: user,
            bundleIdentifier: bundleIdentifier,
            teamCandidates: teamCandidates(profile),
            mergeBinary: mergeBinary
        )

        return Built(
            dictionary: rules.entitlements,
            profileKeys: profileEntitlements.count,
            totalKeys: rules.entitlements.count,
            teamIdentifier: rules.teamIdentifier
        )
    }

    /// Ghi plist XML vào thư mục làm việc để truyền cho zsign.
    static func write(_ dictionary: [String: Any], in directory: URL) throws -> URL {
        let data = try PropertyListSerialization.data(
            fromPropertyList: dictionary,
            format: .xml,
            options: 0
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("plist")
        try data.write(to: url, options: .atomic)
        return url
    }
}
