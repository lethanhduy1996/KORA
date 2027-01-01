import Foundation
import ZsignC

extension KoraTargetProfile {
    static func load(_ cert: CertificatePair) throws -> Self {
        guard cert.revoked != true, (cert.expiration ?? .distantFuture) > Date() else {
            throw KoraToolError("Chứng chỉ đã hết hạn hoặc bị thu hồi.")
        }
        guard let url = Storage.shared.getFile(.provision, from: cert),
              Storage.shared.getFile(.certificate, from: cert) != nil else {
            throw KoraToolError("Không tìm thấy cặp P12 và mobileprovision. Hãy nhập lại bộ chứng chỉ.")
        }
        return try Self(Data(contentsOf: url))
    }
}

struct KoraChildSigning {
    let target: KoraChildTarget
    let profile: KoraTargetProfile
    let expected: [String: Any]

    static func prepare(_ app: URL, certificate: CertificatePair) async throws -> [Self] {
        let children = try KoraChildTarget.read(app)
        guard !children.isEmpty else { return [] }
        let main = try KoraInstallMetadata(info: Data(contentsOf: app.appendingPathComponent("Info.plist")))
        let parent = try KoraTargetProfile.load(certificate)
        try parent.scope.require(main.identifier)
        let leaf = try KoraSigningReview.checkPair(certificate, parent.profile)
        let profiles = await MainActor.run {
            Storage.shared.getAllCertificates().compactMap { try? KoraTargetProfile.load($0) }
        }
        // Only our staging directory owns this sibling. It never enters the IPA.
        let plans = URL(fileURLWithPath: app.path + ".kora-plans", isDirectory: true)
        try FileManager.default.createDirectory(at: plans, withIntermediateDirectories: false)
        return try children.map { target in
            let id = target.identifier
            guard let matched = parent.child(id, parentID: main.identifier, leaf: leaf, available: profiles) else {
                throw KoraToolError("Thiếu hồ sơ cùng chứng chỉ cho \(id). Hãy nhập hồ sơ của tiện ích và ký lại.")
            }
            var requested = [String: Any]()
            if let data = LCGetMachOEntitlements(target.executable.path),
               let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
                requested = dict
            }
            let grants = try matched.grants(id, requested: requested)
            let xml = try PropertyListSerialization.data(fromPropertyList: grants.values, format: .xml, options: 0)
            try xml.write(to: plans.appendingPathComponent(id + ".plist"), options: .withoutOverwriting)
            try matched.raw.write(to: target.folder.appendingPathComponent("embedded.mobileprovision"), options: .atomic)
            return Self(target: target, profile: matched, expected: grants.values)
        }
    }

    func verify() throws {
        try KoraProfileCheck.verify(app: target.folder, original: profile.raw, remove: false)
        guard let raw = LCGetMachOEntitlements(target.executable.path),
              let actual = (try? PropertyListSerialization.propertyList(from: raw, options: [], format: nil)) as? [String: Any],
              NSDictionary(dictionary: expected).isEqual(to: actual) else {
            throw KoraToolError("Quyền ký của \(target.identifier) khác với hồ sơ đã chọn. Chưa lưu ứng dụng.")
        }
    }
}
