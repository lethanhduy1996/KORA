import Foundation
import ZsignC

enum KoraSigningReview {
    static func plan(_ app: URL, bundle: String, cert: CertificatePair, custom: URL?) throws -> KoraGrantPlan {
        guard let profile = CertificateReader(Storage.shared.getFile(.provision, from: cert)).decoded,
              let grants = profile.Entitlements, !grants.isEmpty else {
            throw KoraToolError("Không đọc được quyền từ mobileprovision đã chọn.")
        }
        guard profile.ExpirationDate > Date(), (cert.expiration ?? .distantFuture) > Date(), cert.revoked != true else {
            throw KoraToolError("Hồ sơ hoặc chứng chỉ đã hết hạn hay bị thu hồi.")
        }
        var requested = [String: Any]()
        if let bin = Bundle(url: app)?.executableURL,
           let raw = LCGetMachOEntitlements(bin.path),
           let object = try? PropertyListSerialization.propertyList(from: raw, options: [], format: nil) {
            requested = object as? [String: Any] ?? [:]
        }
        var extra = [String: Any]()
        if let custom {
            guard let raw = try? Data(contentsOf: custom),
                  let object = try? PropertyListSerialization.propertyList(from: raw, options: [], format: nil),
                  let dictionary = object as? [String: Any] else {
                throw KoraToolError("Tệp quyền đã chọn bị thiếu hoặc sai định dạng. Vui lòng chọn lại.")
            }
            extra = dictionary
        }
        return try KoraGrantPlan.resolve(permitted: grants.mapValues { $0.value },
            prefixes: profile.ApplicationIdentifierPrefix ?? [], teams: profile.TeamIdentifier,
            bundle: bundle, requested: requested, custom: extra)
    }
}
