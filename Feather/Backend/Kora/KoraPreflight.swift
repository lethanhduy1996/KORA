//
//  KoraPreflight.swift
//  KORA
//
//  Kiểm tra trước khi ký: chứng chỉ có dùng được không, bundle ID có khớp
//  hồ sơ cấp phép không, iOS tối thiểu có vượt máy không, có bị trùng app
//  đã ký không. Sai mấy chỗ này thì ký xong cài vẫn không được.
//

import Foundation
import CoreData
import UIKit

struct KoraPreflightIssue: Identifiable {
    enum Level: Int, Comparable {
        case info = 0
        case warning = 1
        case blocking = 2

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String {
            switch self {
            case .info: return "Thông tin"
            case .warning: return "Cảnh báo"
            case .blocking: return "Chặn"
            }
        }
    }

    let id = UUID()
    let level: Level
    let title: String
    let detail: String
}

enum KoraPreflight {
    struct Report {
        let bundleID: String
        let appVersion: String
        let issues: [KoraPreflightIssue]

        var canSign: Bool { !issues.contains { $0.level == .blocking } }
        var summary: String {
            if issues.isEmpty { return "Không thấy vấn đề gì. Ký được." }
            let blocking = issues.filter { $0.level == .blocking }.count
            let warning = issues.filter { $0.level == .warning }.count
            return "\(blocking) lỗi chặn · \(warning) cảnh báo"
        }
    }

    static func check(app: AppInfoPresentable, certificate: CertificatePair?) -> Report {
        var issues: [KoraPreflightIssue] = []

        guard let directory = Storage.shared.getAppDirectory(for: app) else {
            return Report(
                bundleID: app.identifier ?? "-",
                appVersion: app.version ?? "-",
                issues: [
                    KoraPreflightIssue(
                        level: .blocking,
                        title: "Không tìm thấy gói ứng dụng",
                        detail: "Thư mục .app không còn trên máy. Nhập lại IPA rồi ký."
                    )
                ]
            )
        }

        let plist = (NSDictionary(contentsOf: directory.appendingPathComponent("Info.plist")) as? [String: Any]) ?? [:]
        let bundleID = plist["CFBundleIdentifier"] as? String ?? app.identifier ?? "-"
        let version = plist["CFBundleShortVersionString"] as? String ?? app.version ?? "-"

        // 1. Chứng chỉ
        if let cert = certificate {
            if cert.revoked == true {
                issues.append(.init(level: .blocking, title: "Chứng chỉ đã bị thu hồi", detail: "Thu hồi rồi thì ký cũng không cài được. Thêm chứng chỉ khác."))
            }
            if let expiration = cert.expiration, expiration <= Date() {
                issues.append(.init(level: .blocking, title: "Chứng chỉ đã hết hạn", detail: "Hết hạn lúc \(KoraFormat.date(expiration))."))
            } else if let expiration = cert.expiration,
                      expiration.timeIntervalSinceNow < 86_400 {
                issues.append(.init(level: .warning, title: "Chứng chỉ còn dưới 1 ngày", detail: "Ký xong app sẽ hết hạn rất nhanh. Nên đổi chứng chỉ mới trước."))
            }

            if let profile = Storage.shared.getProvisionFileDecoded(for: cert) {
                issues.append(contentsOf: profileIssues(profile: profile, bundleID: bundleID, certificate: cert))
            } else {
                issues.append(.init(level: .warning, title: "Không đọc được hồ sơ cấp phép", detail: "mobileprovision bị hỏng hoặc thiếu. Ký có thể lỗi."))
            }
        } else {
            issues.append(.init(level: .blocking, title: "Chưa chọn chứng chỉ", detail: "Cần chứng chỉ .p12 + mobileprovision để ký."))
        }

        // 2. iOS tối thiểu của app so với máy đang chạy
        let minimum = (plist["MinimumOSVersion"] as? String) ?? (plist["LSMinimumSystemVersion"] as? String)
        if let minimum, let required = osVersion(minimum) {
            let current = osVersion(UIDevice.current.systemVersion) ?? "0"
            if compare(required, current) == .orderedDescending {
                issues.append(.init(level: .warning, title: "App cần iOS \(minimum) trở lên", detail: "Máy này chạy iOS \(UIDevice.current.systemVersion): cài sẽ báo không tương thích."))
            }
        }

        // 3. Trùng bundle ID với app đã ký / đã nhập
        let duplicates = duplicatedApps(bundleID: bundleID, excluding: app.uuid)
        if !duplicates.isEmpty {
            issues.append(.init(level: .warning, title: "Trùng bundle ID", detail: "Đã có \(duplicates.count) mục cùng ID (\(duplicates.prefix(2).joined(separator: ", "))). iOS sẽ ghi đè lên nhau."))
        }

        // 4. Dung lượng trống
        let free = KoraDisk.free
        if free > 0, free < 500 * 1_024 * 1_024 {
            issues.append(.init(level: .warning, title: "Máy gần hết dung lượng", detail: "Còn \(KoraFormat.bytes(free)). Ký cần chỗ cho bản sao + IPA."))
        }

        return Report(bundleID: bundleID, appVersion: version, issues: issues)
    }

    // MARK: - Hồ sơ cấp phép

    private static func profileIssues(profile: Certificate, bundleID: String, certificate: CertificatePair) -> [KoraPreflightIssue] {
        var issues: [KoraPreflightIssue] = []

        if profile.ExpirationDate <= Date() {
            issues.append(.init(level: .blocking, title: "Hồ sơ cấp phép đã hết hạn", detail: "Hết hạn lúc \(KoraFormat.date(profile.ExpirationDate))."))
        }

        let entitlements = profile.Entitlements
        let rawAppID = (entitlements?["application-identifier"]?.value as? String)
            ?? (entitlements?["com.apple.application-identifier"]?.value as? String)

        if let rawAppID {
            if !appID(rawAppID, allows: bundleID, profile: profile) {
                issues.append(.init(level: .blocking, title: "Bundle ID không khớp hồ sơ cấp phép", detail: "Hồ sơ cho phép \(rawAppID), app đang là \(bundleID). Đổi Bundle ID trong phần Tuỳ chỉnh cho khớp, hoặc dùng chứng chỉ khác."))
            }
        } else {
            issues.append(.init(level: .warning, title: "Hồ sơ không có application-identifier", detail: "Chứng chỉ doanh nghiệp / đặc biệt: kiểm tra lại với người cấp nếu cài bị lỗi."))
        }

        let restricted = (entitlements?["get-task-allow"]?.value as? Bool) == true
        if restricted == false {
            issues.append(.init(level: .info, title: "Hồ sơ phát hành (distribution)", detail: "Không có get-task-allow: app không chạy được ở chế độ gỡ lỗi, nhưng cài bình thường."))
        }

        if (profile.ProvisionsAllDevices ?? false) == false, (profile.ProvisionedDevices ?? []).isEmpty {
            issues.append(.init(level: .warning, title: "Hồ sơ không có thiết bị nào", detail: "Hồ sơ theo thiết bị nhưng danh sách trống: iOS sẽ từ chối cài."))
        }

        if certificate.revoked == true {
            issues.append(.init(level: .blocking, title: "Chứng chỉ bị thu hồi", detail: "Hồ sơ vẫn còn nhưng khoá ký đã bị Apple thu hồi."))
        }

        return issues
    }

    /// Apple cấp `TEAMID.bundle.id` hoặc dạng `TEAMID.*`.
    private static func appID(_ raw: String, allows bundleID: String, profile: Certificate) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var pattern = trimmed

        let known = (profile.ApplicationIdentifierPrefix ?? []) + profile.TeamIdentifier
        if let dot = trimmed.firstIndex(of: ".") {
            let prefix = String(trimmed[..<dot])
            if known.contains(prefix) || prefix.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil {
                pattern = String(trimmed[trimmed.index(after: dot)...])
            }
        }

        if pattern == "*" { return true }
        if pattern.hasSuffix("*") {
            return bundleID.hasPrefix(String(pattern.dropLast()))
        }
        return pattern == bundleID
    }

    // MARK: - Trùng ID

    private static func duplicatedApps(bundleID: String, excluding uuid: String?) -> [String] {
        var names: [String] = []

        let signedRequest: NSFetchRequest<Signed> = Signed.fetchRequest()
        signedRequest.predicate = NSPredicate(format: "identifier == %@", bundleID)
        if let rows = try? Storage.shared.context.fetch(signedRequest) {
            names.append(contentsOf: rows.filter { $0.uuid != uuid }.compactMap { $0.name })
        }

        let importedRequest: NSFetchRequest<Imported> = Imported.fetchRequest()
        importedRequest.predicate = NSPredicate(format: "identifier == %@", bundleID)
        if let rows = try? Storage.shared.context.fetch(importedRequest) {
            names.append(contentsOf: rows.compactMap { $0.name })
        }

        return names
    }

    // MARK: - Phiên bản

    private static func osVersion(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".").compactMap { Int($0) }
        return parts.isEmpty ? nil : parts
    }

    private static func compare(_ lhs: [Int], _ rhs: [Int]) -> ComparisonResult {
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left < right { return .orderedAscending }
            if left > right { return .orderedDescending }
        }
        return .orderedSame
    }
}

enum KoraDisk {
    static var free: Int64 {
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }
}
