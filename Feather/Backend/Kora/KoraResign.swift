//
//  KoraResign.swift
//  KORA
//
//  Tự ký lại ứng dụng trước khi chứng chỉ hết hạn (mất chứng chỉ là app chết),
//  và ký lại trực tiếp từ kho đã ký — không cần IPA gốc.
//

import Foundation
import CoreData

enum KoraResignFailure: LocalizedError {
    case noCertificate
    case missingApp
    case signing(String)

    var errorDescription: String? {
        switch self {
        case .noCertificate:
            return "Chưa có chứng chỉ còn hiệu lực để ký lại."
        case .missingApp:
            return "Không tìm thấy gói ứng dụng trên máy. Hãy nhập lại IPA rồi ký."
        case .signing(let reason):
            return reason
        }
    }
}

enum KoraResign {
    // MARK: - Truy vấn

    /// Toàn bộ ứng dụng đã ký, mới nhất trước.
    static func signedApps() -> [Signed] {
        let request: NSFetchRequest<Signed> = Signed.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
        return (try? Storage.shared.context.fetch(request)) ?? []
    }

    static func expiry(of app: Signed) -> Date? {
        app.certificate?.expiration
    }

    /// Số ngày còn lại của chứng chỉ đã dùng để ký app này.
    static func daysLeft(_ app: Signed) -> Int? {
        guard let date = expiry(of: app) else { return nil }
        return Int(floor(date.timeIntervalSince(Date()) / 86_400))
    }

    static func needsResign(_ app: Signed, threshold: Int) -> Bool {
        if app.certificate?.revoked == true { return true }
        guard let date = expiry(of: app) else { return false }
        let limit = Double(max(0, threshold)) * 86_400
        return date.timeIntervalSinceNow <= limit
    }

    static func defaultCertificate() -> CertificatePair? {
        let certificates = Storage.shared.getAllCertificates()
        if let preferred = certificates.first(where: { $0.isDefault == true && $0.revoked != true }) {
            return preferred
        }
        return certificates.first {
            $0.revoked != true && ($0.expiration ?? .distantPast) > Date()
        }
    }

    /// Chứng chỉ còn hiệu lực gần hết hạn nhất (dùng cho thông báo).
    static func mostUrgentCertificate() -> CertificatePair? {
        Storage.shared.getAllCertificates()
            .filter { $0.revoked != true && ($0.expiration ?? .distantPast) > Date() }
            .min { ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture) }
    }

    // MARK: - Ký lại

    /// Ký lại một ứng dụng đã có trong kho. Không cần IPA gốc.
    @MainActor
    static func resign(_ app: Signed, certificate: CertificatePair? = nil) async throws {
        guard let cert = certificate ?? app.certificate ?? defaultCertificate() else {
            throw KoraResignFailure.noCertificate
        }
        guard Storage.shared.getAppDirectory(for: app) != nil else {
            throw KoraResignFailure.missingApp
        }

        // Ký lại thì giữ nguyên định danh / tên / phiên bản và KHÔNG tiêm lại
        // tweak (tránh tiêm 2 lần vào bản đã tiêm).
        var options = OptionsManager.shared.options
        options.signingOption = .default
        options.appIdentifier = nil
        options.appName = nil
        options.appVersion = nil
        options.injectionFiles = []
        options.experiment_replaceSubstrateWithEllekit = false

        let name = app.name ?? "?"
        let handler = SigningHandler(app: app, options: options)
        handler.appCertificate = cert

        do {
            try await handler.copy()
            try await handler.modify()
        } catch {
            try? await handler.clean()
            KoraLog.error("resign", "\(name): \(error.localizedDescription)")
            throw KoraResignFailure.signing(error.localizedDescription)
        }

        KoraLog.info("resign", "\(name) · \(cert.nickname ?? cert.uuid ?? "cert")")
        KoraWidgetBridge.publish()

        if KoraSettings.shared.replaceOnResign {
            Storage.shared.deleteApp(for: app)
        }
    }

    // MARK: - Quét tự động

    /// Quét và ký lại những app sắp hết hạn. Chạy khi mở app / quay lại app.
    @MainActor
    static func autoSweep(force: Bool = false) async {
        let settings = KoraSettings.shared
        guard settings.autoResign || force else { return }

        if !force, let last = settings.lastSweep, Date().timeIntervalSince(last) < 1_800 {
            return
        }
        settings.lastSweep = Date()

        KoraWidgetBridge.publish()

        let targets = signedApps().filter { needsResign($0, threshold: settings.resignDays) }
        guard !targets.isEmpty else {
            KoraLog.info("resign", "quét: không có app nào tới hạn")
            noteCertificateExpiry()
            return
        }

        KoraLog.info("resign", "quét: \(targets.count) app tới hạn")
        var done = 0
        var failed: [String] = []

        for app in targets {
            let name = app.name ?? "?"
            do {
                try await resign(app)
                done += 1
            } catch {
                KoraLog.error("resign", "\(name): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
                failed.append(name)
            }
        }

        if settings.notifyResign {
            if done > 0, failed.isEmpty {
                KoraNotify.shared.post(
                    title: "KORA · Đã ký lại",
                    body: "\(done) ứng dụng đã được ký lại trước khi chứng chỉ hết hạn."
                )
            } else if done > 0 {
                KoraNotify.shared.post(
                    title: "KORA · Ký lại một phần",
                    body: "Xong \(done), lỗi \(failed.count): \(failed.prefix(3).joined(separator: ", "))"
                )
            } else if !failed.isEmpty {
                KoraNotify.shared.post(
                    title: "KORA · Ký lại thất bại",
                    body: failed.prefix(3).joined(separator: ", ")
                )
            }
        }

        NotificationCenter.default.post(name: .koraResignDidFinish, object: nil)
    }

    /// Nhắc chứng chỉ sắp hết hạn (mỗi ngày một lần).
    @MainActor
    static func noteCertificateExpiry() {
        let settings = KoraSettings.shared
        guard settings.notifyResign else { return }
        guard let cert = mostUrgentCertificate(), let expiry = cert.expiration else { return }

        let days = Int(floor(expiry.timeIntervalSinceNow / 86_400))
        guard days <= 3 else { return }

        if let last = settings.lastExpiryNotice, Calendar.current.isDateInToday(last) { return }
        settings.lastExpiryNotice = Date()

        KoraNotify.shared.post(
            title: "KORA · Chứng chỉ sắp hết hạn",
            body: "\(cert.nickname ?? "Chứng chỉ") còn \(max(0, days)) ngày. Thêm chứng chỉ mới rồi ký lại để app không bị dừng."
        )
    }
}

extension Notification.Name {
    static let koraResignDidFinish = Notification.Name("kora.resign.didFinish")
}
