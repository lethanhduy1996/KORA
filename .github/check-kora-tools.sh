#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
  echo 'import Foundation'
  sed -n '/^\/\/ BEGIN KORA BUNDLE RULE$/,/^\/\/ END KORA BUNDLE RULE$/p' Feather/Views/Settings/Certificates/Info/CertificatesInfoView.swift
  sed -n '/^\/\/ BEGIN KORA PROFILE BYTES$/,/^\/\/ END KORA PROFILE BYTES$/p' Feather/Utilities/CertificateReader/CertificateReader.swift
  cat Feather/Utilities/AnyCodable.swift
  cat Feather/Utilities/CertificateReader/Models/CertificateModel.swift
  cat Feather/Backend/Kora/KoraFileRules.swift Feather/Backend/Kora/KoraGrantPlan.swift
  cat <<'SWIFT'
func requireFailure(_ test: () throws -> Void) {
    do { try test(); fatalError("Unexpected acceptance") } catch {}
}
func run() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    let real = root.appendingPathComponent("Ảnh.txt")
    let other = root.appendingPathComponent("B.txt")
    let data = Data([42,0,1,2,3])
    try data.write(to: real)
    try data.write(to: other)
    let link = root.appendingPathComponent("link")
    try fm.createSymbolicLink(at: link, withDestinationURL: real)
    requireFailure { try KoraFileRules.check(link, root: root) }
    for invalid in [" ", ".hidden", "..", "a/b", "A\\B", "a:b", "Signed", "Certificates", "Unsigned", "Inbox", "Archives", "KORA Files"] {
        requireFailure { _ = try KoraFileRules.destination(root, invalid) }
    }
    requireFailure { try KoraFileRules.apply([(real, "C.txt"), (other, "c.txt")], to: root, root: root, copy: false) }
    requireFailure { try KoraFileRules.apply([(real, "B.txt")], to: root, root: root, copy: false) }
    precondition(fm.fileExists(atPath: real.path))
    let renamed = KoraFileRules.renamed(real, prefix: "D_", suffix:"_a", index: 12, keep: true)
    precondition(renamed == "D_Ảnh012_a.txt")
    try KoraFileRules.apply([(real, renamed), (other, "D.txt")], to: root, root: root, copy: false)
    let reread = try Data(contentsOf: root.appendingPathComponent(renamed))
    precondition(reread == data && !fm.fileExists(atPath: real.path))
    let dir = root.appendingPathComponent("sub", isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    requireFailure { try KoraFileRules.apply([(dir, "loop")], to: dir, root: root, copy: true) }
    try KoraFileRules.apply([(root.appendingPathComponent(renamed), renamed)], to: dir, root: root, copy: true)
    precondition(fm.fileExists(atPath: dir.appendingPathComponent(renamed).path))
    precondition(KoraFileRules.exportName("", name: "Mẫu", version: "1", bundle: "x.y", stamp: 1) == "Mẫu_1_1.ipa")
    precondition(KoraFileRules.exportName("{id}.ipa", name: "A", version: "1", bundle: "x.y", stamp: 1) == "x.y.ipa")
    precondition(!KoraFileRules.exportName("../../A", name:"A", version:"1", bundle:"x", stamp:1).contains("/"))
    let plist = try PropertyListSerialization.data(fromPropertyList: ["First":["a","b"]], format: .binary, options: 0)
    let xml = try KoraFileRules.plist(plist, as: .xml)
    let binary = try KoraFileRules.plist(xml, as: .binary)
    precondition(binary.starts(with: Data("bplist".utf8)))
    requireFailure { _ = try KoraFileRules.plist(data, as: .xml) }
    print("KORA file, directory, naming and plist checks passed")

    let allowed: [String:Any] = ["application-identifier":"OLD1234567.com.demo.*", "com.apple.developer.team-identifier":"NEW1234567",
        "keychain-access-groups":["OLD1234567.*"], "com.apple.security.application-groups":["group.team"], "get-task-allow":false, "aps-environment":"production"]
    let now = Date()
    let sample: [String:Any] = ["TeamIdentifier":["NEW1234567"],"ApplicationIdentifierPrefix":["OLD1234567"],"ProvisionsAllDevices":true,
        "AppIDName":"Fixture","CreationDate":now,"ExpirationDate":now,"Platform":["iOS"],"Name":"Demo","TeamName":"Example","TimeToLive":10,"UUID":"123","Version":1,"Entitlements":allowed]
    let payload = try PropertyListSerialization.data(fromPropertyList:sample,format:.xml,options:0)
    let envelope = Data([0,255]) + payload + Data([0,2,255])
    let decoded = try PropertyListDecoder().decode(Certificate.self, from: KoraProfileBytes.xml(envelope)!)
    precondition(decoded.ProvisionsAllDevices == true && decoded.derEncodedProfile == nil)
    precondition(KoraProfileBytes.xml(Data([1,2])) == nil)
    let needs: [String:Any] = ["keychain-access-groups":["OLD1234567.share","FOREIGN.id"], "com.apple.security.application-groups":["group.team","group.other"],"aps-environment":"development","get-task-allow":true,"unlisted":true]
    func resolve(_ id: String, _ grants: [String: Any]) throws -> KoraGrantPlan {
        try KoraGrantPlan.resolve(permitted: grants, prefixes:["OLD1234567"], teams:["NEW1234567"], bundle:id, requested:needs, custom:["fake":true])
    }
    let result = try resolve("com.demo.a", decoded.Entitlements!.mapValues { $0.value })
    precondition(result.values["application-identifier"] as? String == "OLD1234567.com.demo.a")
    precondition(result.values["com.apple.developer.team-identifier"] as? String == "NEW1234567")
    precondition(result.values["keychain-access-groups"] as? [String] == ["OLD1234567.com.demo.a","OLD1234567.share"])
    precondition(result.values["com.apple.security.application-groups"] as? [String] == ["group.team"])
    precondition(result.values["aps-environment"] as? String == "production")
    precondition(result.values["get-task-allow"] == nil && result.values["unlisted"] == nil && result.values["fake"] == nil)
    precondition(result.skipped.contains("keychain-access-groups") && result.skipped.contains("fake"))
    requireFailure { _ = try resolve("com.demo.a", [:]) }
    requireFailure { _ = try resolve("com.demo2.a", allowed) }
    requireFailure { _ = try resolve("com.demo.*", allowed) }
    let minimal = try resolve("com.demo.a", ["application-identifier":"OLD1234567.com.demo.a"])
    precondition(minimal.values["get-task-allow"] == nil && minimal.values["keychain-access-groups"] == nil)
    print("KORA profile decode, identity, allowlist and entitlement checks passed")
}
try run()
SWIFT
} > "$tmp/main.swift"
swift "$tmp/main.swift"
