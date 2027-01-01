//
//  KoraWidgetBridge.swift
//  KORA
//
//  Cầu nối cho Widget + Share Extension: ghi bản tóm tắt (số app đã ký,
//  ngày hết hạn chứng chỉ, app tới hạn) vào App Group để tiến trình ngoài
//  đọc được, và nhờ WidgetKit vẽ lại.
//
//  App Group mặc định: group.com.duyle.vietsign
//  (phải khai báo trong Signing & Capabilities của cả 3 target).
//

import Foundation
import WidgetKit

enum KoraWidgetBridge {
    static let appGroup = "group.com.duyle.vietsign"
    static let shareFolder = "Inbox"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }

    /// Ghi bản tóm tắt mới nhất cho Widget đọc.
    @MainActor
    static func publish() {
        guard let defaults else { return }

        let apps = KoraResign.signedApps()
        let due = apps.filter { KoraResign.needsResign($0, threshold: KoraSettings.shared.resignDays) }.count
        let cert = KoraResign.mostUrgentCertificate()

        defaults.set(apps.count, forKey: "kora.widget.signed")
        defaults.set(due, forKey: "kora.widget.due")
        defaults.set(cert?.nickname ?? "—", forKey: "kora.widget.certName")
        defaults.set(cert?.expiration, forKey: "kora.widget.certExpiry")
        defaults.set(Date(), forKey: "kora.widget.updated")

        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Thư mục nhận tệp từ Share Extension.
    static var inbox: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(shareFolder, isDirectory: true)
    }

    /// Lấy các tệp .ipa Share Extension đã đưa vào hàng chờ.
    static func drainSharedFiles() -> [URL] {
        guard let inbox else { return [] }
        let manager = FileManager.default
        let items = (try? manager.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
        return items.filter { ["ipa", "tipa", "zip"].contains($0.pathExtension.lowercased()) }
    }
}
