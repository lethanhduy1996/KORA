import Foundation

struct KoraTargetProfile {
    let profile: Certificate
    let raw: Data
    let scope: KoraProfileScope

    init(_ data: Data) throws {
        guard let xml = KoraProfileBytes.xml(data),
              let parsed = try? PropertyListDecoder().decode(Certificate.self, from: xml) else {
            throw KoraToolError("Không đọc được mobileprovision. Hãy nhập lại hồ sơ.")
        }
        guard parsed.ExpirationDate > Date() else { throw KoraToolError("Mobileprovision đã hết hạn.") }
        guard !(parsed.DeveloperCertificates ?? []).isEmpty else { throw KoraToolError("Hồ sơ thiếu chứng chỉ ký.") }
        profile = parsed
        raw = data
        scope = try KoraProfileScope(permitted: (parsed.Entitlements ?? [:]).mapValues { $0.value },
                                     prefixes: parsed.ApplicationIdentifierPrefix ?? [], teams: parsed.TeamIdentifier)
    }

    var direct: Bool { profile.ProvisionsAllDevices == true || !(profile.ProvisionedDevices ?? []).isEmpty }

    func child(_ id: String, parentID: String, leaf: Data?, available: [Self]) -> Self? {
        guard scope.rule.accepts(parentID), id.hasPrefix(parentID + "."), KoraBundleRule.valid(id) else { return nil }
        if let leaf, profile.DeveloperCertificates?.contains(leaf) == true {
            let match = available.filter { candidate in
                guard candidate.scope.team == scope.team, candidate.scope.prefix == scope.prefix,
                      candidate.scope.rule.accepts(id),
                      candidate.profile.DeveloperCertificates?.contains(leaf) == true,
                      candidate.profile.ProvisionsAllDevices == profile.ProvisionsAllDevices,
                      candidate.direct == direct else { return false }
                if let devices = profile.ProvisionedDevices, !devices.isEmpty {
                    return !Set(devices).isDisjoint(with: candidate.profile.ProvisionedDevices ?? [])
                }
                return true
            }
            if let exact = match.first(where: { !$0.scope.rule.wildcard }) { return exact }
            if !scope.rule.accepts(id) { return match.first }
        }
        return scope.rule.accepts(id) ? self : nil
    }

    func grants(_ id: String, requested: [String: Any]) throws -> KoraGrantPlan {
        try KoraGrantPlan.resolve(permitted: (profile.Entitlements ?? [:]).mapValues { $0.value },
                                  prefixes: profile.ApplicationIdentifierPrefix ?? [], teams: profile.TeamIdentifier,
                                  bundle: id, requested: requested, custom: [:])
    }
}

struct KoraChildTarget {
    let folder: URL
    let relative: String
    let identifier: String
    let executable: URL
    let widget: Bool

    static func read(_ app: URL, excluding removed: [String] = []) throws -> [Self] {
        let fm = FileManager.default
        var result = [Self]()
        var ids = Set<String>()
        for name in ["PlugIns", "Extensions"] {
            let dir = app.appendingPathComponent(name, isDirectory: true)
            guard fm.fileExists(atPath: dir.path), !removed.contains(name) else { continue }
            try KoraFileRules.check(dir, root: app)
            for url in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) where url.pathExtension == "appex" {
                let path = name + "/" + url.lastPathComponent
                guard !removed.contains(path) else { continue }
                try KoraFileRules.check(url, root: app)
                let file = url.appendingPathComponent("Info.plist")
                try KoraFileRules.check(file, root: app)
                let data = try Data(contentsOf: file)
                let info = try KoraInstallMetadata(info: data)
                let executable = url.appendingPathComponent(info.executable)
                try KoraFileRules.check(executable, root: app)
                guard KoraBundleRule.valid(info.identifier), ids.insert(info.identifier.lowercased()).inserted else {
                    throw KoraToolError("Định danh không hợp lệ hoặc bị trùng ở \(url.lastPathComponent).")
                }
                let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
                let ext = plist?["NSExtension"] as? [String: Any]
                let widget = ext?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
                result.append(Self(folder: url, relative: path, identifier: info.identifier, executable: executable, widget: widget))
            }
        }
        return result.sorted { $0.relative < $1.relative }
    }
}
