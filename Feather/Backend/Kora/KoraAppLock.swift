//
//  KoraAppLock.swift
//  KORA
//
//  Khoá app bằng Face ID / Touch ID / mã mở máy. Trong app có p12 và
//  chứng chỉ ký, ai cầm máy cũng mở được nếu không có lớp này.
//

import Foundation
import Combine
import LocalAuthentication

@MainActor
final class KoraAppLock: ObservableObject {
    static let shared = KoraAppLock()

    @Published private(set) var locked = false
    @Published private(set) var busy = false
    @Published var message: String?

    /// Vừa mở khoá xong thì chưa khoá lại ngay (tránh nhấp nháy khi chuyển app).
    private var lastUnlock = Date.distantPast
    private let grace: TimeInterval = 5

    private var enabled: Bool {
        UserDefaults.standard.bool(forKey: "kora.lock.enabled")
    }

    var isEnabled: Bool { enabled }

    var biometryTitle: String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return "mã mở máy"
        }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "mã mở máy"
        }
    }

    /// Gọi khi app vào nền / mở lại.
    func lockIfNeeded() {
        guard enabled else {
            locked = false
            return
        }
        if Date().timeIntervalSince(lastUnlock) > grace {
            locked = true
        }
    }

    /// Gọi khi vừa bật/tắt khoá trong cài đặt.
    func syncState() {
        if enabled {
            locked = true
        } else {
            locked = false
        }
    }

    func unlock() async {
        guard enabled else {
            locked = false
            return
        }
        guard !busy else { return }
        busy = true
        defer { busy = false }

        let context = LAContext()
        context.localizedCancelTitle = "Huỷ"
        context.localizedFallbackTitle = "Dùng mã mở máy"

        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Máy chưa đặt Face ID / mã mở máy: mở app luôn, không tự nhốt người dùng.
            KoraLog.warn("lock", "no local authentication available: \(error?.localizedDescription ?? "-")")
            locked = false
            return
        }

        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Mở khoá KORA để xem chứng chỉ và ứng dụng đã ký"
            )
            if ok {
                lastUnlock = Date()
                locked = false
                message = nil
            }
        } catch {
            KoraLog.warn("lock", "unlock failed: \(error.localizedDescription)")
            locked = true
            message = "Không mở khoá được. Bấm thử lại."
        }
    }
}
