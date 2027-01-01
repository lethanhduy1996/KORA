#!/bin/bash
set -euo pipefail
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/Sources/Check"
# Reuse the exact dependency already compiled by Xcode, without another fetch.
checkout="$TMPDIR/Feather/iphoneos/SourcePackages/checkouts/ZIPFoundation"
test -f "$checkout/Package.swift"
ln -s "$checkout" "$temp/ZIPFoundation"
mini="$TMPDIR/Feather/iphoneos/SourcePackages/checkouts/Zip/Zip/minizip"
test -f "$mini/include/Minizip.h"
ln -s "$mini" "$temp/Minizip"
cat > "$temp/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Check", platforms: [.macOS(.v13)],
    dependencies: [.package(path: "ZIPFoundation")],
    targets: [
        .target(name: "Minizip", path: "Minizip", exclude: ["module"], linkerSettings: [.linkedLibrary("z")]),
        .executableTarget(name: "Check", dependencies: ["Minizip", .product(name: "ZIPFoundation", package: "ZIPFoundation")])
    ])
SWIFT
sed '/^struct KoraInspectionView:/,$d' Feather/Views/TabView/KoraInspectionView.swift > "$temp/Sources/Check/main.swift"
cp Feather/Backend/Kora/KoraIPAWriter.swift Feather/Backend/Kora/KoraFileRules.swift Feather/Backend/Kora/KoraPack.swift "$temp/Sources/Check/"
cat >> "$temp/Sources/Check/main.swift" <<'SWIFT'
func exercise(_ url: URL) throws {
    let report = try KoraReport.inspect(url)
    let folder = try KoraReport.unpack(url)
    print("EXTRACT", url.lastPathComponent, report.count, report.expanded, folder.path)
    guard FileManager.default.fileExists(atPath: folder.path) else { fatalError("Missing folder") }
}
let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let sample = base.appendingPathComponent("Bộ mẫu", isDirectory: true)
try FileManager.default.createDirectory(at: sample, withIntermediateDirectories: false)
let note = sample.appendingPathComponent("Ghi chú.txt")
try Data("Chào KORA".utf8).write(to: note)
try KoraPack.create([sample], target: base.appendingPathComponent("Tệp.zip"), root: base, compress: true)
try exercise(base.appendingPathComponent("Tệp.zip"))
let roundTrip = try Data(contentsOf: base.appendingPathComponent("Giải nén Tệp/Bộ mẫu/Ghi chú.txt"))
precondition(roundTrip == Data("Chào KORA".utf8))
print("KORA ZIP creation and extraction passed")
let fixture = base.appendingPathComponent("Test.app", isDirectory: true)
try FileManager.default.createDirectory(at: fixture.appendingPathComponent("_CodeSignature"), withIntermediateDirectories: true)
let info = ["CFBundleIdentifier":"com.example.test","CFBundleExecutable":"Demo","CFBundleShortVersionString":"1.6.0","CFBundleVersion":"25"]
try PropertyListSerialization.data(fromPropertyList:info,format:.binary,options:0).write(to:fixture.appendingPathComponent("Info.plist"))
try Data(repeating:0x55,count:524300).write(to:fixture.appendingPathComponent("Demo"))
try Data([0,1,2,255]).write(to:fixture.appendingPathComponent("_CodeSignature/CodeResources"))
try Data([0,2,3,255]).write(to:fixture.appendingPathComponent("embedded.mobileprovision"))
for speed: Int32 in [0,1,-1,9] {
    let out = base.appendingPathComponent("archive\(speed).ipa")
    let result = try KoraIPAWriter.write(app: fixture, to: out, level: speed, install: true) { _ in }
    precondition(result.build == "25" && result.identifier == "com.example.test" && result.executable == "Demo")
}
print("IPA packing checked with all four compression settings")
for arg in CommandLine.arguments.dropFirst() {
    do { try exercise(URL(fileURLWithPath: arg)) }
    catch { print(error.localizedDescription); exit(1) }
}
SWIFT
cp packages/KORA.ipa "$temp/App.ipa"
cd "$temp"
python3 - <<'PY'
import zipfile
with zipfile.ZipFile('Demo.zip','w',zipfile.ZIP_DEFLATED) as z:
    for i in range(61):
        z.writestr(f'folder {i%4}/tệp-{i}.txt',b'a'*(i*300))
    z.writestr('empty',b'')
    z.writestr('asset.bin',b'X'*(72189076-sum(x.file_size for x in z.infolist())))
PY
swift run Check "$temp/Demo.zip" "$temp/App.ipa" "$temp/Demo.zip"
python3 - <<'PY'
from pathlib import Path
import zipfile
for package in Path('.').glob("archive*.ipa"):
    with zipfile.ZipFile(package) as z:
        assert z.testzip() is None
        assert (z.getinfo("Payload/Test.app/Demo").external_attr>>16)==0o100755
        for entry in z.namelist():
            if not entry.endswith('/'): assert z.read(entry)==Path(entry[len("Payload/"):]).read_bytes()
for name,folder in [('Demo.zip','Demo'),('Demo.zip','Demo (2)'),('App.ipa','App')]:
    with zipfile.ZipFile(name) as z:
        for item in z.infolist():
            if not item.is_dir():
                assert (Path('Giải nén '+folder)/item.filename).read_bytes()==z.read(item),item.filename
        print('Verified extracted bytes:',folder,len(z.infolist()))
PY
