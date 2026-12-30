//
//  KoraBackup.swift
//  KORA
//
//  Xuất / khôi phục cấu hình KORA ra một tệp .kora (JSON).
//  Chỉ chứa cấu hình + danh sách hàng đợi, KHÔNG chứa chứng chỉ, p12,
//  mật khẩu hay bất kỳ khoá riêng tư nào.
//

import Foundation
import SwiftUI
import NimbleExtensions

enum KoraBackup {
    static let format = "kora-backup"
    static let fileExtension = "kora"
    static let version = "1.0.0"

    /// Chỉ những khoá này thuộc về cấu hình KORA và được phép sao lưu.
    static let prefixes = ["Kora.", "kora.", "Feather.", "vietsign.", "signing_options"]

    struct Summary {
        let settings: Int
        let queue: Int
        let version: String
        let exportedAt: Date
    }

    enum Failure: LocalizedError {
        case unreadable
        case wrongFormat

        var errorDescription: String? {
            switch self {
            case .unreadable: return String.localized("Could not read the backup file.")
            case .wrongFormat: return String.localized("This file is not a KORA backup.")
            }
        }
    }

    static var suggestedName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "KORA-\(formatter.string(from: Date())).\(fileExtension)"
    }

    @MainActor
    static func export() throws -> URL {
        var settings: [String: Any] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            guard prefixes.contains(where: { key.hasPrefix($0) }) else { continue }
            guard JSONSerialization.isValidJSONObject(["value": value]) else { continue }
            settings[key] = value
        }

        let queue: [[String: Any]] = KoraImportQueue.shared.items.map { item in
            [
                "name": item.name,
                "path": item.url.path,
                "done": item.stage == .done
            ]
        }

        let payload: [String: Any] = [
            "format": format,
            "version": version,
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "settings": settings,
            "queue": queue
        ]

        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        let url = URL.documentsDirectory.appendingPathComponent(suggestedName)
        try data.write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func restore(from url: URL) throws -> Summary {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        guard
            let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            payload["format"] as? String == format,
            let settings = payload["settings"] as? [String: Any]
        else {
            throw Failure.wrongFormat
        }

        var applied = 0
        for (key, value) in settings {
            guard prefixes.contains(where: { key.hasPrefix($0) }) else { continue }
            UserDefaults.standard.set(value, forKey: key)
            applied += 1
        }

        var restoredQueue = 0
        if let rows = payload["queue"] as? [[String: Any]] {
            var files: [URL] = []
            for row in rows {
                guard let path = row["path"] as? String, row["done"] as? Bool != true else { continue }
                guard FileManager.default.fileExists(atPath: path) else { continue }
                files.append(URL(fileURLWithPath: path))
            }
            if !files.isEmpty {
                KoraImportQueue.shared.add(files)
                restoredQueue = files.count
            }
        }

        NotificationCenter.default.post(name: .koraLanguageDidChange, object: nil)

        let exportedAt = (payload["exportedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
        let restoredVersion = payload["version"] as? String ?? "-"
        return Summary(settings: applied, queue: restoredQueue, version: restoredVersion, exportedAt: exportedAt)
    }
}
