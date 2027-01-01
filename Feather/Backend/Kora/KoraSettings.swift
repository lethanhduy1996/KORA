//
//  KoraSettings.swift
//  KORA
//
//  Cài đặt cho các tính năng nâng cao: tự ký lại, thông báo, khoá app,
//  nhật ký chẩn đoán. Tất cả lưu trong UserDefaults để không phải đổi
//  mô hình dữ liệu (không cần migrate Core Data).
//

import Foundation
import Combine

@MainActor
final class KoraSettings: ObservableObject {
    static let shared = KoraSettings()

    private enum Key {
        static let autoResign      = "kora.resign.auto"
        static let resignDays      = "kora.resign.days"
        static let replaceOnResign = "kora.resign.replace"
        static let notifyResign    = "kora.resign.notify"
        static let notifyQueue     = "kora.notify.queue"
        static let lockEnabled     = "kora.lock.enabled"
        static let diagnostics     = "kora.diagnostics.enabled"
        static let lastSweep       = "kora.resign.lastSweep"
        static let lastExpiryNote  = "kora.cert.lastNote"
    }

    private let defaults = UserDefaults.standard

    /// Tự ký lại ứng dụng trước khi chứng chỉ hết hạn.
    @Published var autoResign: Bool {
        didSet { defaults.set(autoResign, forKey: Key.autoResign) }
    }

    /// Còn bao nhiêu ngày thì ký lại (0–14).
    @Published var resignDays: Int {
        didSet { defaults.set(resignDays, forKey: Key.resignDays) }
    }

    /// Ký lại xong thì xoá bản cũ (tránh thư viện bị trùng).
    @Published var replaceOnResign: Bool {
        didSet { defaults.set(replaceOnResign, forKey: Key.replaceOnResign) }
    }

    /// Gửi thông báo khi ký lại xong / lỗi.
    @Published var notifyResign: Bool {
        didSet { defaults.set(notifyResign, forKey: Key.notifyResign) }
    }

    /// Gửi thông báo khi hàng đợi nhập xong.
    @Published var notifyQueue: Bool {
        didSet { defaults.set(notifyQueue, forKey: Key.notifyQueue) }
    }

    /// Khoá app bằng Face ID / Touch ID / mã máy.
    @Published var appLock: Bool {
        didSet { defaults.set(appLock, forKey: Key.lockEnabled) }
    }

    /// Ghi nhật ký chẩn đoán.
    @Published var diagnostics: Bool {
        didSet { defaults.set(diagnostics, forKey: Key.diagnostics) }
    }

    private init() {
        let store = UserDefaults.standard
        store.register(defaults: [
            Key.autoResign: true,
            Key.resignDays: 2,
            Key.replaceOnResign: true,
            Key.notifyResign: true,
            Key.notifyQueue: true,
            Key.lockEnabled: false,
            Key.diagnostics: true
        ])

        autoResign = store.bool(forKey: Key.autoResign)
        resignDays = min(14, max(0, store.integer(forKey: Key.resignDays)))
        replaceOnResign = store.bool(forKey: Key.replaceOnResign)
        notifyResign = store.bool(forKey: Key.notifyResign)
        notifyQueue = store.bool(forKey: Key.notifyQueue)
        appLock = store.bool(forKey: Key.lockEnabled)
        diagnostics = store.bool(forKey: Key.diagnostics)
    }

    /// Lần quét ký lại gần nhất (dùng để chống quét liên tục).
    var lastSweep: Date? {
        get { defaults.object(forKey: Key.lastSweep) as? Date }
        set {
            defaults.set(newValue, forKey: Key.lastSweep)
            objectWillChange.send()
        }
    }

    /// Lần cuối đã nhắc chứng chỉ sắp hết hạn.
    var lastExpiryNotice: Date? {
        get { defaults.object(forKey: Key.lastExpiryNote) as? Date }
        set {
            defaults.set(newValue, forKey: Key.lastExpiryNote)
            objectWillChange.send()
        }
    }

    /// Đọc nhanh cho phần chạy nền (không qua MainActor).
    nonisolated static var diagnosticsEnabled: Bool {
        UserDefaults.standard.object(forKey: Key.diagnostics) as? Bool ?? true
    }

    nonisolated static var autoResignEnabled: Bool {
        UserDefaults.standard.object(forKey: Key.autoResign) as? Bool ?? true
    }
}
