#!/bin/bash
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
{
    echo 'import Foundation'
    echo 'import CryptoKit'
    sed -n '/^\/\/ BEGIN KORA PROFILE CHECK$/,/^\/\/ END KORA PROFILE CHECK$/p' Feather/Utilities/Handlers/ZsignHandler.swift
    sed -n '/^\/\/ BEGIN KORA PLIST IMPORT$/,/^\/\/ END KORA PLIST IMPORT$/p' Feather/Views/Signing/SigningEntitlementsView.swift
    cat <<'SWIFT'
func checkProfile() throws {
    let fm = FileManager.default
    let app = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let seal = app.appendingPathComponent("_CodeSignature/CodeResources")
    try fm.createDirectory(at: seal.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: app) }
    let profile = app.appendingPathComponent("embedded.mobileprovision")
    let sample = Data([1, 0, 2, 3, 0, 44])
    let hash = Data(SHA256.hash(data: sample))
    func record(_ digest: Data?) throws {
        var entries = [String: Any]()
        if let digest { entries[profile.lastPathComponent] = ["hash2": digest] }
        try PropertyListSerialization.data(fromPropertyList: ["files2":entries], format: .xml, options: 0).write(to: seal)
    }
    func rejects(_ expected: KoraProfileCheck.Problem, remove: Bool = false) throws {
        do {
            try KoraProfileCheck.verify(app: app, original: sample, remove: remove)
            fatalError("Unexpected acceptance")
        } catch let problem as KoraProfileCheck.Problem {
            precondition(problem == expected)
        }
    }
    try record(hash)
    try rejects(.missing)
    try Data([0]).write(to: profile)
    try rejects(.changed)
    try sample.write(to: profile)
    try KoraProfileCheck.verify(app: app, original: sample, remove: false)
    try rejects(.unexpected, remove: true)
    try record(Data([0]))
    try rejects(.unsealed)
    try record(nil)
    try rejects(.unsealed)
    try fm.removeItem(at: profile)
    try KoraProfileCheck.verify(app: app, original: sample, remove: true)
    print("7 provisioning checks passed")
}
func checkPicker() throws {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let original = folder.appendingPathComponent("old.plist")
    var selection = original
    func choose(_ result: Result<URL, Error>) throws {
        guard let url = try KoraPlistCopy.selectedURL(result) else { return }
        selection = try KoraPlistCopy.store(url)
    }
    try choose(.failure(NSError(domain: NSCocoaErrorDomain, code: 3072, userInfo: nil)))
    precondition(selection == original)
    for name in ["bad.plist", "cert.mobileprovision", "cert.p12", "empty", "array"] {
        let url = folder.appendingPathComponent(name)
        let value: Any = name == "array" ? (["item"] as Any) : (["test": true] as Any)
        var payload = try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
        if name == "bad.plist" { payload = Data([1, 2, 3]) }
        if name == "empty" { payload = Data() }
        try payload.write(to: url)
        do { try choose(.success(url)); fatalError("Invalid selection accepted") } catch {}
        precondition(selection == original)
    }
    for name in ["one.plist", "two.entitlements", "no-extension"] {
        let url = folder.appendingPathComponent(name)
        let data = try PropertyListSerialization.data(fromPropertyList: ["sample":true], format: name == "one.plist" ? .xml : .binary, options: 0)
        try data.write(to: url)
        try choose(.success(url))
        let copy = try Data(contentsOf: selection)
        precondition(copy == data && selection != url && selection.lastPathComponent == name)
        try fm.removeItem(at: selection.deletingLastPathComponent())
    }
    print("9 picker checks passed")
}
try checkProfile()
try checkPicker()
SWIFT
} > "$tmp/check.swift"
swift "$tmp/check.swift"
