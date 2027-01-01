//
//  KoraNotify.swift
//  KORA
//
//  Thông báo cục bộ: chứng chỉ sắp hết hạn, ký lại xong, hàng đợi nhập xong.
//  Không dùng máy chủ đẩy thông báo, tất cả chạy trên máy.
//

import Foundation
import UserNotifications

final class KoraNotify: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = KoraNotify()

    private var didInstall = false

    /// Gọi một lần lúc app khởi động để thông báo hiện cả khi app đang mở.
    func install() {
        guard !didInstall else { return }
        didInstall = true
        UNUserNotificationCenter.current().delegate = self
    }

    @discardableResult
    func request() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            KoraLog.info("notify", "authorization: \(granted)")
            return granted
        } catch {
            KoraLog.warn("notify", "authorization failed: \(error.localizedDescription)")
            return false
        }
    }

    func post(title: String, body: String, id: String = UUID().uuidString) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                KoraLog.warn("notify", "post failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
