import Foundation
import ZsignC
import Security

enum KoraSigningReview {
    static func checkInstall(_ app: URL) throws {
        let profileURL = app.appendingPathComponent("embedded.mobileprovision")
        guard let raw = try? Data(contentsOf: profileURL), let source = KoraProfileBytes.xml(raw),
              let profile = try? PropertyListDecoder().decode(Certificate.self, from: source) else {
            throw KoraToolError("Gói cũ thiếu mobileprovision hợp lệ. Hãy ký lại từ dự án gốc trước khi cài.")
        }
        try KoraProfileCheck.verify(app: app, original: raw, remove: false)
        let info = try KoraInstallMetadata(info: Data(contentsOf: app.appendingPathComponent("Info.plist")))
        guard profile.ExpirationDate > Date() else { throw KoraToolError("Hồ sơ bên trong ứng dụng đã hết hạn. Hãy ký lại bằng hồ sơ còn hạn.") }
        guard profile.ProvisionsAllDevices == true || !(profile.ProvisionedDevices ?? []).isEmpty else {
            throw KoraToolError("Hồ sơ không cấp phép cài trực tiếp trên thiết bị. Hãy chọn hồ sơ phù hợp rồi ký lại.")
        }
        let grants = (profile.Entitlements ?? [:]).mapValues { $0.value }
        let rules = try KoraGrantPlan.resolve(permitted: grants, prefixes: profile.ApplicationIdentifierPrefix ?? [], teams: profile.TeamIdentifier, bundle: info.identifier, requested: [:], custom: [:])
        let executable = app.appendingPathComponent(info.executable)
        guard let data = LCGetMachOEntitlements(executable.path),
              let actual = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String:Any],
              let appID = actual[KoraGrantPlan.appKey] as? String,
              let team = actual[KoraGrantPlan.teamKey] as? String,
              appID == rules.values[KoraGrantPlan.appKey] as? String,
              team == rules.values[KoraGrantPlan.teamKey] as? String else {
            throw KoraToolError("App ID hoặc Team ID trong chữ ký khác hồ sơ. Hãy ký lại dự án bằng đúng chứng chỉ.")
        }
    }

    @discardableResult
    static func checkPair(_ cert: CertificatePair, _ profile: Certificate) throws -> Data? {
        guard let keys = profile.DeveloperCertificates, !keys.isEmpty,
              let path = Storage.shared.getFile(.certificate, from: cert),
              let data = try? Data(contentsOf: path) else { throw KoraToolError("Thiếu P12 hoặc danh sách chứng chỉ trong hồ sơ.") }
        let options = [kSecImportExportPassphrase as String: cert.password ?? ""]
        var imported: CFArray?
        // Security may not support all historical PKCS#12 encodings. Zsign also
        // imports the credential. Only reject a mismatch established by Security.
        guard SecPKCS12Import(data as CFData, options as CFDictionary, &imported) == errSecSuccess,
              let entries = imported as? [[String:Any]], let first = entries.first,
              let value = first[kSecImportItemIdentity as String],
              CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else { return nil }
        let identity = value as! SecIdentity
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let leaf = certificate else {
            throw KoraToolError("Không đọc được danh tính ký trong P12.")
        }
        let bytes = SecCertificateCopyData(leaf) as Data
        guard keys.contains(bytes) else {
            throw KoraToolError("P12 không có trong danh sách chứng chỉ của mobileprovision. Hãy chọn hai tệp thuộc cùng bộ.")
        }
        return bytes
    }

    static func plan(_ app: URL, bundle: String, cert: CertificatePair, custom: URL?) throws -> KoraGrantPlan {
        guard let profile = CertificateReader(Storage.shared.getFile(.provision, from: cert)).decoded,
              let grants = profile.Entitlements, !grants.isEmpty else {
            throw KoraToolError("Không đọc được quyền từ mobileprovision đã chọn.")
        }
        guard profile.ExpirationDate > Date(), (cert.expiration ?? .distantFuture) > Date(), cert.revoked != true else {
            throw KoraToolError("Hồ sơ hoặc chứng chỉ đã hết hạn hay bị thu hồi.")
        }
        try checkPair(cert, profile)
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
